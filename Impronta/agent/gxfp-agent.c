/*
 * gxfp-agent — quando gxfpd riconosce l'impronta a schermo bloccato, scrive la password
 * nella schermata di blocco e preme Invio. Basato su gxfp-agent di MateBookFP.
 * Binario separato e stabile: il permesso Accessibilità è legato alla sua firma, quindi
 * resta valido anche quando si ricompila il resto. Log: /tmp/gxfp-agent.log
 */
#include <ApplicationServices/ApplicationServices.h>
#include <CoreFoundation/CoreFoundation.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

#define GXFPD_AGENT_SOCK "/var/run/gxfpd-agent.sock"

static volatile sig_atomic_t stop_req;
static void on_sig(int s) { (void)s; stop_req = 1; }

static void logw(const char *m)
{
	time_t t = time(NULL);
	char ts[32];

	strftime(ts, sizeof(ts), "%Y%m%d-%H%M%S", localtime(&t));
	fprintf(stderr, "%s %s\n", ts, m);
}

static int locked(void)
{
	CFDictionaryRef d = CGSessionCopyCurrentDictionary();
	int l = 0;

	if (d) {
		CFBooleanRef b = CFDictionaryGetValue(d, CFSTR("CGSSessionScreenIsLocked"));
		l = b && CFBooleanGetValue(b);
		CFRelease(d);
	}
	return l;
}

static void post_key(CGEventSourceRef src, CGKeyCode code, UniChar ch, int use_char)
{
	for (int down = 1; down >= 0; down--) {
		CGEventRef e = CGEventCreateKeyboardEvent(src, code, down);

		if (use_char)
			CGEventKeyboardSetUnicodeString(e, 1, &ch);
		CGEventPost(kCGHIDEventTap, e);
		CFRelease(e);
		usleep(6000);
	}
}

static void type_password(const char *pw)
{
	CGEventSourceRef src = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
	CFStringRef s = CFStringCreateWithCString(NULL, pw, kCFStringEncodingUTF8);
	CFIndex n = s ? CFStringGetLength(s) : 0;

	post_key(src, 56, 0, 0);		/* Shift: wakes the display and focuses the field */
	usleep(150000);
	for (CFIndex i = 0; i < n; i++)
		post_key(src, 0, CFStringGetCharacterAtIndex(s, i), 1);
	post_key(src, 36, 0, 0);		/* Return */
	if (s) CFRelease(s);
	if (src) CFRelease(src);
}

int main(void)
{
	int failed = 0;

	signal(SIGTERM, on_sig);
	signal(SIGPIPE, SIG_IGN);
	setvbuf(stderr, NULL, _IOLBF, 0);
	if (!AXIsProcessTrusted())
		logw("manca il permesso Accessibilita' per /usr/local/bin/gxfp-agent: la password non verra' scritta");

	while (!stop_req) {
		struct sockaddr_un a = { .sun_family = AF_UNIX };
		char line[512];
		size_t n = 0;
		int s;

		sleep(1);
		if (!locked()) {
			failed = 0;
			continue;
		}
		if (failed)
			continue;	/* one failure per lock: never retype a wrong password */

		s = socket(AF_UNIX, SOCK_STREAM, 0);
		strlcpy(a.sun_path, GXFPD_AGENT_SOCK, sizeof(a.sun_path));
		if (s < 0 || connect(s, (struct sockaddr *)&a, sizeof(a))) {
			if (s >= 0)
				close(s);
			sleep(4);
			continue;
		}
		(void)!write(s, "UNLOCK\n", 7);
		for (;;) {
			struct pollfd p = { s, POLLIN, 0 };
			int r = poll(&p, 1, 1000);
			char c;

			if (r == 0) {
				if (!locked())
					break;
				continue;
			}
			if (read(s, &c, 1) != 1)
				break;
			if (c != '\n' && n + 1 < sizeof(line)) {
				line[n++] = c;
				continue;
			}
			line[n] = 0;
			n = 0;
			if (!strncmp(line, "PW ", 3)) {
				type_password(line + 3);
				memset_s(line, sizeof(line), 0, sizeof(line));
				sleep(3);
				if (locked()) {
					failed = 1;
					logw("ancora bloccato dopo aver scritto la password (cambiata? rifai setpw)");
				} else {
					logw("sbloccato con l'impronta");
				}
				break;
			}
			if (!strcmp(line, "NOPW") || !strcmp(line, "NOTEMPLATE") || !strncmp(line, "ERROR", 5)) {
				logw(line);
				failed = !strcmp(line, "NOPW") || !strcmp(line, "NOTEMPLATE");
				if (!failed)
					sleep(5);	/* sensor missing (no kext) or lost: retry later */
				break;
			}
		}
		memset_s(line, sizeof(line), 0, sizeof(line));
		close(s);
	}
	return 0;
}
