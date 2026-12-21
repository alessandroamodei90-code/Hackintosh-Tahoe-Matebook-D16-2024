/*
 * pam_gxfp — impronta (GXFP5130) per sudo tramite il servizio gxfpd.
 * Basato su pam_gxfp di MateBookFP (MIT).
 *
 *   auth  sufficient  /usr/local/lib/pam/pam_gxfp.so  [timeout=10]
 *
 * MATCH -> PAM_SUCCESS. Altrimenti PAM_AUTHINFO_UNAVAIL / PAM_AUTH_ERR e sudo passa
 * alla password. Niente impronta nelle sessioni SSH o se gxfpd non risponde
 * (per esempio avviando senza GXFP5130.kext).
 */
#include <security/pam_appl.h>
#include <security/pam_modules.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#define GXFPD_SOCK "/var/run/gxfpd.sock"

static void info(pam_handle_t *ph, const char *msg)
{
	const struct pam_conv *conv = NULL;
	struct pam_message m = { PAM_TEXT_INFO, (char *)msg };
	const struct pam_message *mp = &m;
	struct pam_response *resp = NULL;

	if (pam_get_item(ph, PAM_CONV, (const void **)&conv) != PAM_SUCCESS || !conv || !conv->conv)
		return;
	conv->conv(1, &mp, &resp, conv->appdata_ptr);
	if (resp) {
		free(resp->resp);
		free(resp);
	}
}

static int read_line(int fd, char *buf, size_t cap)
{
	size_t n = 0;

	while (n + 1 < cap) {
		ssize_t r = read(fd, buf + n, 1);
		if (r <= 0)
			return -1;
		if (buf[n] == '\n')
			break;
		n++;
	}
	buf[n] = 0;
	return (int)n;
}

PAM_EXTERN int pam_sm_authenticate(pam_handle_t *ph, int flags, int argc, const char **argv)
{
	const char *user = NULL;
	int timeout = 10, s, rc = PAM_AUTHINFO_UNAVAIL;
	struct sockaddr_un a = { .sun_family = AF_UNIX };
	struct timeval tv;
	char req[160], line[128];

	(void)flags;
	for (int i = 0; i < argc; i++)
		if (!strncmp(argv[i], "timeout=", 8))
			timeout = atoi(argv[i] + 8);
	if (getenv("SSH_CONNECTION") || getenv("SSH_TTY"))
		return PAM_AUTHINFO_UNAVAIL;
	if (pam_get_user(ph, &user, NULL) != PAM_SUCCESS || !user || !*user)
		return PAM_AUTHINFO_UNAVAIL;

	s = socket(AF_UNIX, SOCK_STREAM, 0);
	strlcpy(a.sun_path, GXFPD_SOCK, sizeof(a.sun_path));
	if (s < 0 || connect(s, (struct sockaddr *)&a, sizeof(a)) != 0) {
		if (s >= 0)
			close(s);
		return PAM_AUTHINFO_UNAVAIL;
	}
	tv.tv_sec = timeout + 15;
	tv.tv_usec = 0;
	setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));

	snprintf(req, sizeof(req), "VERIFY %s %d\n", user, timeout);
	if (write(s, req, strlen(req)) < 0) {
		close(s);
		return PAM_AUTHINFO_UNAVAIL;
	}
	while (read_line(s, line, sizeof(line)) >= 0) {
		if (!strcmp(line, "READY"))
			info(ph, "Appoggia il dito sul tasto di accensione (oppure aspetta per la password)...");
		else if (!strcmp(line, "RETRY"))
			info(ph, "Impronta non riconosciuta, riprova.");
		else if (!strcmp(line, "MATCH")) {
			rc = PAM_SUCCESS;
			break;
		} else if (!strcmp(line, "NOMATCH")) {
			rc = PAM_AUTH_ERR;
			break;
		} else {
			break;	/* TIMEOUT, NOTEMPLATE, ERROR */
		}
	}
	close(s);
	return rc;
}

PAM_EXTERN int pam_sm_setcred(pam_handle_t *ph, int flags, int argc, const char **argv)
{
	(void)ph;
	(void)flags;
	(void)argc;
	(void)argv;
	return PAM_SUCCESS;
}
