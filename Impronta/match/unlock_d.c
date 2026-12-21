/*
 * unlock_d.c — lato servizio dello sblocco con impronta (incluso da gxfp_fp.c).
 * Stesso schema di MateBookFP (unlock.c), riscritto per gxfpmoc:
 *   - `gxfp_fp setpw <utente>` (root): verifica la password (OpenDirectory) e la salva nel
 *     portachiavi di Sistema (cifrato, solo root), servizio "gxfp-unlock";
 *   - /var/run/gxfpd-agent.sock: una richiesta UNLOCK vale solo se il client è
 *     /usr/local/bin/gxfp-agent, lanciato dall'utente della console, con lo schermo di
 *     quell'utente bloccato. Impronta riconosciuta -> "PW <password>".
 * Il login all'avvio non è gestito (come Touch ID dopo un riavvio).
 */
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <OpenDirectory/OpenDirectory.h>
#include <Security/Security.h>
#include <libproc.h>
#include <pwd.h>
#include <readpassphrase.h>
#include <sys/ucred.h>

#define GXFPD_AGENT_SOCK "/var/run/gxfpd-agent.sock"
#define GXFP_AGENT_BIN   "/usr/local/bin/gxfp-agent"
#define KC_SERVICE       "gxfp-unlock"
#define KC_SYSTEM        "/Library/Keychains/System.keychain"

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

static int pw_verify(const char *user, const char *pw)
{
	CFErrorRef err = NULL;
	int ok = 0;
	ODNodeRef node = ODNodeCreateWithNodeType(kCFAllocatorDefault, kODSessionDefault,
						  kODNodeTypeLocalNodes, &err);
	CFStringRef u = CFStringCreateWithCString(NULL, user, kCFStringEncodingUTF8);
	CFStringRef p = CFStringCreateWithCString(NULL, pw, kCFStringEncodingUTF8);
	ODRecordRef rec = node ? ODNodeCopyRecord(node, kODRecordTypeUsers, u, NULL, &err) : NULL;

	if (rec)
		ok = ODRecordVerifyPassword(rec, p, &err);
	if (rec) CFRelease(rec);
	if (node) CFRelease(node);
	CFRelease(u);
	CFRelease(p);
	if (err) CFRelease(err);
	return ok;
}

static SecKeychainRef kc_system(void)
{
	SecKeychainRef kc = NULL;

	return SecKeychainOpen(KC_SYSTEM, &kc) == errSecSuccess ? kc : NULL;
}

static void pw_delete(SecKeychainRef kc, const char *user)
{
	SecKeychainItemRef item = NULL;

	if (SecKeychainFindGenericPassword(kc, strlen(KC_SERVICE), KC_SERVICE, strlen(user), user,
					   NULL, NULL, &item) == errSecSuccess && item) {
		SecKeychainItemDelete(item);
		CFRelease(item);
	}
}

static int pw_store(const char *user, const char *pw)
{
	SecKeychainRef kc = kc_system();
	SecAccessRef access = NULL;
	SecKeychainItemRef item = NULL;
	int ok;

	if (!kc)
		return 0;
	pw_delete(kc, user);
	/* No trusted-app list: the System keychain is readable by root only, and the ad-hoc
	 * signature of gxfp_fp changes on every rebuild. */
	if (SecAccessCreate(CFSTR("gxfp unlock"), NULL, &access) == errSecSuccess) {
		CFArrayRef acls = NULL;

		if (SecAccessCopyACLList(access, &acls) == errSecSuccess) {
			for (CFIndex i = 0; i < CFArrayGetCount(acls); i++) {
				SecACLRef acl = (SecACLRef)CFArrayGetValueAtIndex(acls, i);
				CFArrayRef apps = NULL;
				CFStringRef desc = NULL;
				SecKeychainPromptSelector sel = 0;

				if (SecACLCopyContents(acl, &apps, &desc, &sel) == errSecSuccess) {
					SecACLSetContents(acl, NULL, desc ? desc : CFSTR("gxfp"), 0);
					if (apps) CFRelease(apps);
					if (desc) CFRelease(desc);
				}
			}
			CFRelease(acls);
		}
	}
	{
		SecKeychainAttribute attrs[] = {
			{ kSecServiceItemAttr, (UInt32)strlen(KC_SERVICE), (void *)KC_SERVICE },
			{ kSecAccountItemAttr, (UInt32)strlen(user), (void *)user },
			{ kSecLabelItemAttr, (UInt32)strlen(KC_SERVICE), (void *)KC_SERVICE },
		};
		SecKeychainAttributeList list = { 3, attrs };

		ok = SecKeychainItemCreateFromContent(kSecGenericPasswordItemClass, &list,
						      (UInt32)strlen(pw), pw, kc, access, &item) == errSecSuccess;
	}
	if (item) CFRelease(item);
	if (access) CFRelease(access);
	CFRelease(kc);
	return ok;
}

static char *pw_load(const char *user)
{
	SecKeychainRef kc = kc_system();
	UInt32 len = 0;
	void *data = NULL;
	char *out = NULL;

	if (!kc)
		return NULL;
	if (SecKeychainFindGenericPassword(kc, strlen(KC_SERVICE), KC_SERVICE, strlen(user), user,
					   &len, &data, NULL) == errSecSuccess && data) {
		out = calloc(1, len + 1);
		if (out)
			memcpy(out, data, len);
		memset(data, 0, len);
		SecKeychainItemFreeContent(NULL, data);
	}
	CFRelease(kc);
	return out;
}

static void pw_free(char *pw)
{
	if (pw) {
		memset_s(pw, strlen(pw), 0, strlen(pw));
		free(pw);
	}
}

/* from_stdin: password on one line of stdin (used by Impronta.app through a private FIFO) */
static int cmd_setpw(const char *user, int from_stdin)
{
	char pw[256];
	int rc = 1;

	if (!getpwnam(user)) {
		fprintf(stderr, "utente sconosciuto\n");
		return 2;
	}
	if (from_stdin) {
		size_t n;

		if (!fgets(pw, sizeof(pw), stdin))
			return 2;
		n = strcspn(pw, "\n");
		pw[n] = 0;
		if (n == 0)
			return 2;
	} else if (!readpassphrase("Password di login (per lo sblocco con l'impronta): ", pw, sizeof(pw),
				   RPP_REQUIRE_TTY))
		return 2;
	if (!pw_verify(user, pw))
		printf("Password sbagliata, niente salvato.\n");
	else if (!pw_store(user, pw))
		printf("Scrittura nel portachiavi di Sistema non riuscita.\n");
	else {
		printf("Password salvata nel portachiavi di Sistema (solo root).\n");
		rc = 0;
	}
	memset_s(pw, sizeof(pw), 0, sizeof(pw));
	return rc;
}

/* 1 locked, 0 unlocked, -1 user not on console */
static int screen_locked_for_uid(uid_t uid)
{
	int locked = -1;
	io_registry_entry_t root = IORegistryGetRootEntry(kIOMainPortDefault);
	CFArrayRef users = IORegistryEntryCreateCFProperty(root, CFSTR("IOConsoleUsers"), NULL, 0);

	if (users && CFGetTypeID(users) == CFArrayGetTypeID())
		for (CFIndex i = 0; i < CFArrayGetCount(users); i++) {
			CFDictionaryRef d = CFArrayGetValueAtIndex(users, i);
			CFNumberRef u = CFDictionaryGetValue(d, CFSTR("kCGSSessionUserIDKey"));
			CFBooleanRef oc = CFDictionaryGetValue(d, CFSTR("kCGSSessionOnConsoleKey"));
			CFBooleanRef l;
			int v = -1;

			if (!u || !CFNumberGetValue(u, kCFNumberIntType, &v) || (uid_t)v != uid)
				continue;
			if (oc && !CFBooleanGetValue(oc))
				continue;
			l = CFDictionaryGetValue(d, CFSTR("CGSSessionScreenIsLocked"));
			locked = (l && CFBooleanGetValue(l)) ? 1 : 0;
		}
	if (users) CFRelease(users);
	return locked;
}

static int peer_is_installed_agent(int fd, uid_t *out_uid)
{
	uid_t uid;
	gid_t gid;
	pid_t pid = 0;
	socklen_t len = sizeof(pid);
	char path[PROC_PIDPATHINFO_MAXSIZE] = { 0 };

	if (getpeereid(fd, &uid, &gid))
		return 0;
	if (getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &len) || pid <= 0)
		return 0;
	if (proc_pidpath(pid, path, sizeof(path)) <= 0 || strcmp(path, GXFP_AGENT_BIN))
		return 0;
	*out_uid = uid;
	return 1;
}

static void handle_agent(int fd)
{
	uid_t uid = 0;
	char buf[64] = { 0 };
	struct passwd *p;
	struct user_tpl *tp;
	struct gxfp_tool tool = { 0 };
	char *pw;
	int nt;

	if (!peer_is_installed_agent(fd, &uid)) {
		say(fd, "ERROR client\n");
		return;
	}
	if (read(fd, buf, sizeof(buf) - 1) <= 0 || uid == 0 || strncmp(buf, "UNLOCK", 6)) {
		say(fd, "ERROR request\n");
		return;
	}
	if (screen_locked_for_uid(uid) != 1) {
		say(fd, "NOTLOCKED\n");
		return;
	}
	p = getpwuid(uid);
	if (!p || !valid_name(p->pw_name)) {
		say(fd, "ERROR user\n");
		return;
	}
	tp = calloc(MAX_TPL, sizeof(*tp));
	if (!tp)
		return;
	nt = load_user(p->pw_name, tp, MAX_TPL);
	if (nt == 0) {
		say(fd, "NOTEMPLATE\n");
		free(tp);
		return;
	}
	pw = pw_load(p->pw_name);
	if (!pw) {
		say(fd, "NOPW\n");
		goto out;
	}
	if (open_sensor(&tool) < 0) {
		say(fd, "ERROR sensor\n");
		goto out;
	}
	say(fd, "READY\n");
	logf_("sblocco %s: schermo bloccato, sensore in attesa%.0d%.0d", p->pw_name, 0, 0);
	while (!stop_req && !client_gone(fd) && screen_locked_for_uid(uid) == 1) {
		struct gxfp_decoded_image img = { 0 };
		GxSiftFeatures *f;
		int best = 0, bt = 0, r = gxfp_tool_wait_finger(&tool, 1, 1000);

		if (r == -ETIMEDOUT)
			continue;
		if (r < 0) {
			logf_("sblocco: sensore perso (%s%d)%.0d", "errore ", r, 0);
			break;	/* the agent reconnects: sensor reopened */
		}
		if (gxfp_tool_capture(&tool, CAPTURE_TIMEOUT, &img) < 0) {
			say(fd, "RETRY\n");
			continue;
		}
		f = features_of(&img);
		gxfp_decoded_image_free(&img);
		for (int i = 0; f && i < nt; i++) {
			int sc = best_score(tp[i].views, tp[i].n, f, NULL);
			if (sc > best) {
				best = sc;
				bt = i;
			}
		}
		logf_("sblocco %s: punteggio %d%.0d", p->pw_name, best, 0);
		if (best >= MATCH_THRESHOLD && screen_locked_for_uid(uid) == 1) {
			char line[300];

			if (best >= MATCH_THRESHOLD + ADAPT_MARGIN)
				learn(tp[bt].name, tp[bt].views, tp[bt].n, tp[bt].ne, f);
			gx_sift_free(f);
			snprintf(line, sizeof(line), "PW %s\n", pw);
			say(fd, line);
			memset_s(line, sizeof(line), 0, sizeof(line));
			break;
		}
		if (f)
			gx_sift_free(f);
		say(fd, "RETRY\n");
		(void)gxfp_tool_wait_finger(&tool, 0, 2000);
	}
	gxfp_tool_close(&tool);
out:
	pw_free(pw);
	for (int i = 0; i < nt; i++)
		for (int j = 0; j < tp[i].n; j++)
			gx_sift_free(tp[i].views[j]);
	free(tp);
}

#pragma clang diagnostic pop
