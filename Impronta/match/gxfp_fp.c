/*
 * gxfp_fp — registrazione e verifica dell'impronta per il GXFP5130 su macOS (prova).
 *
 *   sudo gxfp_fp enroll <nome> [pressioni]   registra un dito (default 30 pressioni, zone guidate)
 *   sudo gxfp_fp verify <nome> [tentativi]   verifica; codice di uscita 0 = riconosciuto
 *   sudo gxfp_fp test <nome> <etichetta> <n>  n prove senza fermarsi (per tarare la soglia)
 *   sudo gxfp_fp setpw <utente>              salva la password di login per lo sblocco
 *   gxfp_fp daemon                           servizio per pam_gxfp (LaunchDaemon)
 *   sudo gxfp_fp rescore <nome>              ricalcola i punteggi delle prove salvate (senza sensore)
 *
 * Cattura: gxfpmoc (demos/common/gxfp_tool.c) su GXFP5130.kext.
 * Confronto: FAST/BRIEF/RANSAC in C di MateBookFP (sigfm.c, goodix_sift.c; LGPL-2.1+),
 * pensato per immagini 80x64 come le nostre.
 *
 * Tutto in /var/db/gxfp (root, 0700): <nome>.gxt con le viste registrate e, per tarare la
 * soglia, le immagini in raccolta/ (dati biometrici: restano solo su questo Mac).
 */
#include "gxfp_tool.h"
#include "goodix_sift.h"
#include "gxfp/algo/common.h"
#include "gxfp/cmd/production_cmd.h"
#include "gxfp/flow/device_recovery.h"
#include "gxfp/io/dev.h"

#include <dirent.h>
#include <errno.h>
#include <poll.h>
#include <signal.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <fcntl.h>
#include <glob.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define DB_DIR		"/var/db/gxfp"
#define PSK_PATH	DB_DIR "/psk_raw32.bin"
#define RAW_DIR		DB_DIR "/raccolta"
#define GXT_MAGIC	0x31545847u	/* "GXT1" */
#define MAX_VIEWS	64
#define MIN_KEYPOINTS	12
#define MATCH_THRESHOLD	7		/* da MateBookFP (GXFP51A0); da tarare sul nostro sensore */
#define CAPTURE_TIMEOUT	20000

static int valid_name(const char *n)
{
	if (!n || !*n || strlen(n) > 48)
		return 0;
	for (const char *p = n; *p; p++)
		if (!((*p >= 'a' && *p <= 'z') || (*p >= 'A' && *p <= 'Z') ||
		      (*p >= '0' && *p <= '9') || *p == '-' || *p == '_'))
			return 0;
	return 1;
}

static int read_file(const char *path, uint8_t **out, size_t *len)
{
	FILE *f = fopen(path, "rb");
	long n;

	if (!f)
		return -errno;
	fseek(f, 0, SEEK_END);
	n = ftell(f);
	fseek(f, 0, SEEK_SET);
	*out = malloc(n > 0 ? (size_t)n : 1);
	if (!*out || fread(*out, 1, (size_t)n, f) != (size_t)n) {
		fclose(f);
		free(*out);
		return -EIO;
	}
	fclose(f);
	*len = (size_t)n;
	return 0;
}

static int save_pgm(const char *path, const struct gxfp_decoded_image *img)
{
	FILE *f = fopen(path, "wb");

	if (!f)
		return -errno;
	fprintf(f, "P5\n%d %d\n4095\n", img->cols, img->rows);
	for (int i = 0; i < img->rows * img->cols; i++) {
		uint16_t v = img->pixels[i];
		fputc(v >> 8, f);
		fputc(v & 0xff, f);
	}
	fclose(f);
	chmod(path, 0600);
	return 0;
}

static int load_pgm(const char *path, struct gxfp_decoded_image *img)
{
	uint8_t *d = NULL;
	size_t len = 0;
	int w, h, mx, off = 0;

	if (read_file(path, &d, &len))
		return -EIO;
	if (sscanf((char *)d, "P5 %d %d %d%n", &w, &h, &mx, &off) != 3 || mx != 4095 ||
	    (size_t)(off + 1 + 2 * w * h) > len) {
		free(d);
		return -EINVAL;
	}
	img->rows = h;
	img->cols = w;
	img->pixels = malloc(sizeof(uint16_t) * w * h);
	for (int i = 0; i < w * h; i++)
		img->pixels[i] = (uint16_t)(d[off + 1 + 2 * i] << 8 | d[off + 2 + 2 * i]);
	free(d);
	return 0;
}

static GxSiftFeatures *features_of(const struct gxfp_decoded_image *img)
{
	int n = img->rows * img->cols;
	double *v = malloc(sizeof(double) * n);
	GxSiftFeatures *f;

	for (int i = 0; i < n; i++)
		v[i] = img->pixels[i];
	f = gx_sift_extract(v, img->cols, img->rows);
	memset(v, 0, sizeof(double) * n);
	free(v);
	return f;
}

/* ---- template file: GXT1, count, then (len32, serialized view) ---- */

static int save_template_ext(const char *name, const char *ext, GxSiftFeatures **views, int n)
{
	char path[256], tmp[256];
	FILE *f;
	uint32_t hdr[2] = { GXT_MAGIC, (uint32_t)n };

	snprintf(path, sizeof(path), DB_DIR "/%s.%s", name, ext);
	snprintf(tmp, sizeof(tmp), DB_DIR "/.%s.%s.tmp", name, ext);
	f = fopen(tmp, "wb");
	if (!f)
		return -errno;
	fwrite(hdr, sizeof(hdr), 1, f);
	for (int i = 0; i < n; i++) {
		GByteArray *b = gx_sift_serialize(views[i]);
		uint32_t l = b ? b->len : 0;

		fwrite(&l, 4, 1, f);
		if (l)
			fwrite(b->data, 1, l, f);
		if (b)
			g_byte_array_free(b, TRUE);
	}
	fclose(f);
	chmod(tmp, 0600);
	return rename(tmp, path) ? -errno : 0;
}

static int load_template_ext(const char *name, const char *ext, GxSiftFeatures **views, int cap)
{
	char path[256];
	uint8_t *d = NULL;
	size_t len = 0, off = 8;
	uint32_t magic, n;
	int got = 0;

	snprintf(path, sizeof(path), DB_DIR "/%s.%s", name, ext);
	if (read_file(path, &d, &len) || len < 8) {
		free(d);
		return -ENOENT;
	}
	memcpy(&magic, d, 4);
	memcpy(&n, d + 4, 4);
	if (magic != GXT_MAGIC || n > (uint32_t)cap) {
		free(d);
		return -EINVAL;
	}
	for (uint32_t i = 0; i < n && off + 4 <= len; i++) {
		uint32_t l;

		memcpy(&l, d + off, 4);
		off += 4;
		if (off + l > len)
			break;
		views[got] = gx_sift_deserialize(d + off, l);
		if (views[got])
			got++;
		off += l;
	}
	free(d);
	return got;
}


#define MAX_ADAPT	24	/* views learnt from successful verifications (FIFO) */
#define ADAPT_MARGIN	3	/* learn only clear matches: score >= threshold + margin */

static int save_template(const char *name, GxSiftFeatures **views, int n)
{
	return save_template_ext(name, "gxt", views, n);
}

/* enrolled views first, then learnt ones; *n_enrolled tells them apart */
static int load_template(const char *name, GxSiftFeatures **views, int *n_enrolled)
{
	int n = load_template_ext(name, "gxt", views, MAX_VIEWS - MAX_ADAPT), a;

	if (n <= 0)
		return n;
	if (n_enrolled)
		*n_enrolled = n;
	a = load_template_ext(name, "adapt", views + n, MAX_ADAPT);
	return n + (a > 0 ? a : 0);
}

static void learn(const char *name, GxSiftFeatures **views, int n, int n_enrolled,
		  GxSiftFeatures *probe)
{
	GxSiftFeatures *ad[MAX_ADAPT];
	int na = n - n_enrolled, k = 0;

	if (na >= MAX_ADAPT) {			/* drop the oldest learnt view */
		for (int i = 1; i < na; i++)
			ad[k++] = views[n_enrolled + i];
	} else {
		for (int i = 0; i < na; i++)
			ad[k++] = views[n_enrolled + i];
	}
	ad[k++] = probe;
	if (save_template_ext(name, "adapt", ad, k) == 0)
		printf("  (vista imparata: %d/%d)\n", k, MAX_ADAPT);
}

static int best_score(GxSiftFeatures **views, int n, GxSiftFeatures *probe, int *second)
{
	int best = 0, sec = 0;

	for (int i = 0; i < n; i++) {
		int s = gx_sift_match(probe, views[i]);

		if (s > best) {
			sec = best;
			best = s;
		} else if (s > sec) {
			sec = s;
		}
	}
	if (second)
		*second = sec;
	return best;
}

/* ---- sensor ---- */

static void logf_(const char *fmt, const char *a, int x, int y);

static int open_sensor_once(struct gxfp_tool *tool)
{
	uint8_t *psk = NULL;
	size_t psk_len = 0;
	int r;

	if (read_file(PSK_PATH, &psk, &psk_len) || psk_len != 32) {
		fprintf(stderr, "chiave %s mancante o non valida\n", PSK_PATH);
		free(psk);
		return -ENOENT;
	}
	r = gxfp_tool_open(tool, "/dev/gxfp", psk, psk_len);
	memset(psk, 0, psk_len);
	free(psk);
	if (r < 0) {
		fprintf(stderr, "apertura sensore: %s\n", strerror(-r));
		return r;
	}
	gxfp_tool_set_fpn_enabled(tool, 1);
	r = gxfp_tool_activate(tool, CAPTURE_TIMEOUT);
	if (r < 0) {
		fprintf(stderr, "attivazione sensore: %s\n", strerror(-r));
		gxfp_tool_close(tool);
	}
	return r;
}

#define PSK_BLOB	DB_DIR "/bb010002-nuovo.bin"
#define REPROV_MARK	"/var/run/gxfpd-chiave-riscritta"	/* /var/run is emptied at boot */
#define NO_REPROV	DB_DIR "/non-riscrivere"	/* set while moving to the Windows key */
#define ERR_INVALID_MAC	(-0x7180)			/* MBEDTLS_ERR_SSL_INVALID_MAC */

/* Same recovery the Linux driver runs after every error: power notify, TLS unlock, MCU reset.
 * Leaves the MCU unlocked, otherwise it only answers the state query. */
static void recover_sensor(void)
{
	struct gxfp_dev dev;

	memset(&dev, 0, sizeof(dev));
	if (gxfp_dev_open(&dev, "/dev/gxfp", O_RDWR | O_NONBLOCK) < 0)
		return;
	(void)gxfp_device_recovery(&dev, 1, 1, 0);
	gxfp_dev_close(&dev);
	usleep(300000);
}

/* The PSK we upload lives only while the sensor is powered: after a power-off the MCU is back
 * on a Windows-sealed key (TLS fails with INVALID_MAC). Upload the SAME blob again. */
static int reprovision(void)
{
	struct gxfp_dev dev;
	uint8_t *blob = NULL;
	size_t len = 0;
	uint32_t ret = 0xffffffffu;
	int r;

	if (gxfp_read_file_all(PSK_BLOB, &blob, &len) < 0 || gxfp_align_blob(&blob, &len) < 0) {
		free(blob);
		return -ENOENT;
	}
	memset(&dev, 0, sizeof(dev));
	r = gxfp_dev_open(&dev, "/dev/gxfp", O_RDWR | O_NONBLOCK);
	if (r == 0) {
		(void)gxfp_dev_flush_rxq(&dev);
		r = gxfp_cmd_production_write_mcu(&dev, blob, (uint16_t)len, &ret);
		if (r == 0 && ret != 0)
			r = -EIO;
		gxfp_dev_close(&dev);
	}
	memset(blob, 0, len);
	free(blob);
	return r;
}

static int open_sensor(struct gxfp_tool *tool)
{
	int r = open_sensor_once(tool);

	if (r >= 0 || r == -ENOENT || r == -EHOSTDOWN || r == -EPERM)
		return r;	/* ok / no key file / no kext or asleep / no write permission */
	recover_sensor();
	if (r == ERR_INVALID_MAC && access(NO_REPROV, F_OK) == 0)
		logf_("chiave diversa nel sensore, riscrittura sospesa (%s): usa importa-chiave-windows.sh%.0d%.0d",
		      NO_REPROV, 0, 0);
	else if (r == ERR_INVALID_MAC && access(REPROV_MARK, F_OK) != 0) {
		int fd, w = reprovision();

		logf_("chiave persa dal sensore (spegnimento?): riscrittura %s%d%.0d",
		      w == 0 ? "riuscita " : "FALLITA ", w, 0);
		fd = open(REPROV_MARK, O_CREAT | O_WRONLY, 0600);	/* at most once per boot */
		if (fd >= 0)
			close(fd);
		if (w == 0)
			recover_sensor();
	}
	r = open_sensor_once(tool);
	if (r < 0)
		recover_sensor();
	return r;
}

/* Waits for a finger, captures, waits for lift. */
static int press_timeout_ms;	/* 0 = wait forever; Impronta.app: 60 s, then give up */

static int press(struct gxfp_tool *tool, struct gxfp_decoded_image *img)
{
	int r = gxfp_tool_wait_finger(tool, 1, press_timeout_ms);

	if (r < 0)
		return r;
	r = gxfp_tool_capture(tool, CAPTURE_TIMEOUT, img);
	if (r < 0)
		return r;
	printf("  ...alza il dito\n");
	fflush(stdout);
	/* The lift event can be missed (seen at press 7 of the first enrollment):
	 * wait at most 3 s, then re-arm finger-down anyway. */
	if (gxfp_tool_wait_finger(tool, 0, 3000) == -ETIMEDOUT)
		usleep(500000);
	return 0;
}

static void stamp(char *buf, size_t n)
{
	time_t t = time(NULL);
	struct tm tm;

	localtime_r(&t, &tm);
	strftime(buf, n, "%Y%m%d-%H%M%S", &tm);
}

/* Names of the enrolled fingers (no biometric data) for Impronta.app, which cannot read DB_DIR. */
#define INDEX_DIR	"/Library/Application Support/Impronta"
static void write_index(void)
{
	glob_t g;
	FILE *f;
	mode_t old = umask(022);

	mkdir(INDEX_DIR, 0755);
	f = fopen(INDEX_DIR "/dita.txt.tmp", "w");
	if (f && glob(DB_DIR "/*.gxt", 0, NULL, &g) == 0) {
		for (size_t i = 0; i < g.gl_pathc; i++) {
			const char *b = strrchr(g.gl_pathv[i], '/') + 1;
			fprintf(f, "%.*s\n", (int)(strlen(b) - 4), b);
		}
		globfree(&g);
	}
	if (f) {
		fclose(f);
		rename(INDEX_DIR "/dita.txt.tmp", INDEX_DIR "/dita.txt");
	}
	umask(old);
}

static int cmd_delete(const char *name)
{
	const char *kinds[] = { "reg", "ver", "test" };
	char path[300];
	glob_t g;
	int n = 0;

	snprintf(path, sizeof(path), DB_DIR "/%s.gxt", name);
	if (unlink(path) != 0) {
		printf("\"%s\" non e' registrato\n", name);
		return 1;
	}
	snprintf(path, sizeof(path), DB_DIR "/%s.adapt", name);
	unlink(path);
	for (int k = 0; k < 3; k++) {
		snprintf(path, sizeof(path), RAW_DIR "/%s-%s-*.pgm", name, kinds[k]);
		if (glob(path, 0, NULL, &g) == 0) {
			for (size_t i = 0; i < g.gl_pathc; i++)
				n += unlink(g.gl_pathv[i]) == 0;
			globfree(&g);
		}
	}
	write_index();
	printf("Eliminato \"%s\" (e %d immagini)\n", name, n);
	return 0;
}

static int cmd_enroll(const char *name, int stages)
{
	struct gxfp_tool tool = { 0 };
	GxSiftFeatures *views[MAX_VIEWS] = { 0 };
	int n = 0, fails = 0;
	char ts[32], path[256];

	if (stages < 4 || stages > MAX_VIEWS)
		stages = 30;
	if (open_sensor(&tool) < 0)
		return 1;
	stamp(ts, sizeof(ts));
	printf("Registrazione di \"%s\": %d pressioni. Segui la zona indicata: il sensore "
	       "e' piccolo e vede solo un pezzo del dito.\n", name, stages);
	while (n < stages && fails < 15) {
		struct gxfp_decoded_image img = { 0 };
		GxSiftFeatures *f;
		int kp;

		static const char *zone[] = { "centro", "centro", "punta (dito piu' in basso)",
			"verso la prima falange (dito piu' in alto)", "lato sinistro",
			"lato destro", "centro ruotato un po' a sinistra",
			"centro ruotato un po' a destra", "come ti viene naturale" };
		printf("[%2d/%d] appoggia il dito: %s\n", n + 1, stages, zone[n % 9]);
		fflush(stdout);
		int pr = press(&tool, &img);

		if (pr == -ETIMEDOUT && press_timeout_ms) {
			printf("Tempo scaduto: nessun dito per %d secondi.\n", press_timeout_ms / 1000);
			break;
		}
		if (pr < 0) {
			fails++;
			printf("  cattura non riuscita, riprova\n");
			continue;
		}
		snprintf(path, sizeof(path), RAW_DIR "/%s-reg-%s-%02d.pgm", name, ts, n + 1);
		save_pgm(path, &img);
		f = features_of(&img);
		gxfp_decoded_image_free(&img);
		kp = f ? (int)gx_sift_keypoints(f) : 0;
		if (kp < MIN_KEYPOINTS) {
			printf("  immagine povera (%d punti), riprova\n", kp);
			if (f)
				gx_sift_free(f);
			fails++;
			continue;
		}
		if (n > 0) {
			int s = best_score(views, n, f, NULL);
			printf("  ok: %d punti, somiglianza con le precedenti %d\n", kp, s);
		} else {
			printf("  ok: %d punti\n", kp);
		}
		views[n++] = f;
	}
	gxfp_tool_close(&tool);
	if (n < stages) {
		printf("Registrazione incompleta (%d/%d): niente salvato.\n", n, stages);
		for (int i = 0; i < n; i++)
			gx_sift_free(views[i]);
		return 1;
	}
	snprintf(path, sizeof(path), DB_DIR "/%s.adapt", name);
	unlink(path);	/* views learnt for the previous enrollment */
	if (save_template(name, views, n) < 0) {
		printf("salvataggio non riuscito\n");
		return 1;
	}
	printf("Registrato \"%s\" (%d viste) in " DB_DIR "/%s.gxt\n", name, n, name);
	write_index();
	for (int i = 0; i < n; i++)
		gx_sift_free(views[i]);
	return 0;
}

static int cmd_verify(const char *name, int tries, const char *label)
{
	int all = label != NULL;   /* test: no stop at first match */
	int hits = 0;
	struct gxfp_tool tool = { 0 };
	GxSiftFeatures *views[MAX_VIEWS] = { 0 };
	int ne = 0, n = load_template(name, views, &ne), ok = 0;
	char ts[32], path[256];

	if (n <= 0) {
		fprintf(stderr, "nessuna registrazione \"%s\"\n", name);
		return 2;
	}
	if (tries < 1 || tries > 50)
		tries = 3;
	if (all && !valid_name(label)) {
		fprintf(stderr, "etichetta non valida\n");
		return 2;
	}
	if (open_sensor(&tool) < 0)
		return 2;
	stamp(ts, sizeof(ts));
	for (int t = 1; t <= tries && (all || !ok); t++) {
		struct gxfp_decoded_image img = { 0 };
		GxSiftFeatures *f;
		int best, sec;

		printf("[%d/%d] appoggia il dito\n", t, tries);
		fflush(stdout);
		if (press(&tool, &img) < 0) {
			printf("  cattura non riuscita\n");
			continue;
		}
		if (all)
			snprintf(path, sizeof(path), RAW_DIR "/%s-test-%s-%s-%02d.pgm", name, label, ts, t);
		else
			snprintf(path, sizeof(path), RAW_DIR "/%s-ver-%s-%02d.pgm", name, ts, t);
		save_pgm(path, &img);
		f = features_of(&img);
		gxfp_decoded_image_free(&img);
		if (!f) {
			printf("  immagine non valida\n");
			continue;
		}
		best = best_score(views, n, f, &sec);
		printf("  punteggio %d (seconda vista %d, soglia %d, %d punti) -> %s\n",
		       best, sec, MATCH_THRESHOLD, gx_sift_keypoints(f),
		       best >= MATCH_THRESHOLD ? "RICONOSCIUTO" : "no");
		ok = best >= MATCH_THRESHOLD;
		hits += ok;
		if (!all && best >= MATCH_THRESHOLD + ADAPT_MARGIN)
			learn(name, views, n, ne, f);
		gx_sift_free(f);
	}
	gxfp_tool_close(&tool);
	for (int i = 0; i < n; i++)
		gx_sift_free(views[i]);
	if (all) {
		printf("%s: %d riconosciute su %d\n", label, hits, tries);
		return 0;
	}
	return ok ? 0 : 1;
}

/* Re-score every saved attempt (raccolta, files named NAME-ver-...pgm) against <name>. */
static int cmd_rescore(const char *name)
{
	GxSiftFeatures *views[MAX_VIEWS] = { 0 };
	int n = load_template(name, views, NULL);
	glob_t g;

	if (n <= 0) {
		fprintf(stderr, "nessuna registrazione \"%s\"\n", name);
		return 2;
	}
	if (glob(RAW_DIR "/*-[vt]e[rs]*.pgm", 0, NULL, &g) != 0) {
		printf("nessuna prova salvata\n");
		return 0;
	}
	for (size_t i = 0; i < g.gl_pathc; i++) {
		struct gxfp_decoded_image img = { 0 };
		GxSiftFeatures *f;
		int best, sec;

		if (load_pgm(g.gl_pathv[i], &img))
			continue;
		f = features_of(&img);
		free(img.pixels);
		if (!f)
			continue;
		best = best_score(views, n, f, &sec);
		printf("%-60s %3d %3d\n", strrchr(g.gl_pathv[i], '/') + 1, best, sec);
		gx_sift_free(f);
	}
	globfree(&g);
	for (int i = 0; i < n; i++)
		gx_sift_free(views[i]);
	return 0;
}

/* ======================================================================
 * daemon: gxfpd for pam_gxfp (sudo). One request per connection, root only.
 *   request:  VERIFY <user> <timeout_s>\n
 *   replies:  READY | RETRY | MATCH | NOMATCH | TIMEOUT | NOTEMPLATE | ERROR <why>
 * Templates of <user>: <user>.gxt and <user>-<finger>.gxt (+ .adapt).
 * The sensor is opened per request and closed after: nothing runs while idle,
 * and a missing kext (internal EFI boot) just answers ERROR -> password.
 * ====================================================================== */

#define GXFPD_SOCK	"/var/run/gxfpd.sock"
#define DAEMON_PRESSES	3
#define MAX_TPL		8

static volatile sig_atomic_t stop_req;
static void on_sig(int s) { (void)s; stop_req = 1; }

static void say(int fd, const char *m) { (void)!write(fd, m, strlen(m)); }

static void logf_(const char *fmt, const char *a, int x, int y)
{
	char ts[32];
	stamp(ts, sizeof(ts));
	fprintf(stderr, "%s ", ts);
	fprintf(stderr, fmt, a, x, y);
	fputc('\n', stderr);
}

static int client_gone(int fd)
{
	struct pollfd p = { fd, POLLIN, 0 };
	char c;

	if (poll(&p, 1, 0) > 0 && (p.revents & (POLLHUP | POLLERR | POLLIN)))
		return recv(fd, &c, 1, MSG_PEEK | MSG_DONTWAIT) <= 0;
	return 0;
}

struct user_tpl {
	char name[64];
	int n, ne;
	GxSiftFeatures *views[MAX_VIEWS];
};

static int load_user(const char *user, struct user_tpl *t, int max)
{
	DIR *d = opendir(DB_DIR);
	struct dirent *e;
	size_t ul = strlen(user);
	int k = 0;

	while (d && (e = readdir(d)) && k < max) {
		size_t n = strlen(e->d_name);

		if (n < 5 || strcmp(e->d_name + n - 4, ".gxt") || strncmp(e->d_name, user, ul) ||
		    !(n - 4 == ul || e->d_name[ul] == '-') || n - 4 >= sizeof(t[k].name))
			continue;
		snprintf(t[k].name, sizeof(t[k].name), "%.*s", (int)(n - 4), e->d_name);
		t[k].n = load_template(t[k].name, t[k].views, &t[k].ne);
		if (t[k].n > 0)
			k++;
	}
	if (d)
		closedir(d);
	return k;
}

/* finger down within the deadline; gives up early if the client left */
static int wait_down(struct gxfp_tool *tool, time_t deadline, int fd)
{
	while (time(NULL) < deadline) {
		int r;

		if (client_gone(fd) || stop_req)
			return -ECANCELED;
		r = gxfp_tool_wait_finger(tool, 1, 400);
		if (r != -ETIMEDOUT)
			return r;
	}
	return -ETIMEDOUT;
}

static void handle(int fd)
{
	char buf[256] = { 0 }, user[64] = { 0 };
	struct user_tpl *tp = calloc(MAX_TPL, sizeof(*tp));
	struct gxfp_tool tool = { 0 };
	int timeout = 10, nt, presses = 0, matched = 0;
	ssize_t n = read(fd, buf, sizeof(buf) - 1);
	time_t deadline;

	if (!tp)
		return;
	if (n <= 0 || sscanf(buf, "VERIFY %63s %d", user, &timeout) < 1 || !valid_name(user)) {
		say(fd, "ERROR request\n");
		free(tp);
		return;
	}
	if (timeout < 3 || timeout > 60)
		timeout = 10;
	nt = load_user(user, tp, MAX_TPL);
	if (nt == 0) {
		say(fd, "NOTEMPLATE\n");
		free(tp);
		return;
	}
	if (open_sensor(&tool) < 0) {
		say(fd, "ERROR sensor\n");
		goto out;
	}
	say(fd, "READY\n");
	deadline = time(NULL) + timeout;
	while (presses < DAEMON_PRESSES && !matched) {
		struct gxfp_decoded_image img = { 0 };
		GxSiftFeatures *f;
		int best = 0, bt = 0, r = wait_down(&tool, deadline, fd);

		if (r == -ECANCELED) {
			logf_("verify %s: client gone%.0d%.0d", user, 0, 0);
			goto close;
		}
		if (r < 0)
			break;
		r = gxfp_tool_capture(&tool, CAPTURE_TIMEOUT, &img);
		if (r < 0) {
			say(fd, "RETRY\n");
			continue;
		}
		f = features_of(&img);
		gxfp_decoded_image_free(&img);
		presses++;
		for (int i = 0; f && i < nt; i++) {
			int sc = best_score(tp[i].views, tp[i].n, f, NULL);
			if (sc > best) {
				best = sc;
				bt = i;
			}
		}
		logf_("verify %s: pressione %d punteggio %d", user, presses, best);
		matched = best >= MATCH_THRESHOLD;
		if (matched && best >= MATCH_THRESHOLD + ADAPT_MARGIN)
			learn(tp[bt].name, tp[bt].views, tp[bt].n, tp[bt].ne, f);
		if (f)
			gx_sift_free(f);
		say(fd, matched ? "MATCH\n" : "RETRY\n");
		(void)gxfp_tool_wait_finger(&tool, 0, 2000);
	}
	if (!matched)
		say(fd, presses ? "NOMATCH\n" : "TIMEOUT\n");
close:
	gxfp_tool_close(&tool);
out:
	for (int i = 0; i < nt; i++)
		for (int j = 0; j < tp[i].n; j++)
			gx_sift_free(tp[i].views[j]);
	free(tp);
}

#include "unlock_d.c"

static int cmd_daemon(void)
{
	struct sockaddr_un a = { .sun_family = AF_UNIX }, aa = { .sun_family = AF_UNIX };
	int s = socket(AF_UNIX, SOCK_STREAM, 0), sa = socket(AF_UNIX, SOCK_STREAM, 0);
	mode_t old;

	signal(SIGPIPE, SIG_IGN);
	signal(SIGTERM, on_sig);
	signal(SIGINT, on_sig);
	setvbuf(stderr, NULL, _IOLBF, 0);
	strlcpy(a.sun_path, GXFPD_SOCK, sizeof(a.sun_path));
	unlink(GXFPD_SOCK);
	old = umask(077);
	if (s < 0 || bind(s, (struct sockaddr *)&a, sizeof(a)) || listen(s, 4)) {
		perror("bind");
		return 1;
	}
	strlcpy(aa.sun_path, GXFPD_AGENT_SOCK, sizeof(aa.sun_path));
	unlink(GXFPD_AGENT_SOCK);
	if (sa < 0 || bind(sa, (struct sockaddr *)&aa, sizeof(aa)) || listen(sa, 4)) {
		perror("bind agent");
		return 1;
	}
	umask(old);
	chmod(GXFPD_SOCK, 0600);
	chmod(GXFPD_AGENT_SOCK, 0666);	/* client, user and lock state checked in handle_agent */
	logf_("gxfpd pronto su %s%.0d%.0d", GXFPD_SOCK, 0, 0);
	while (!stop_req) {
		uid_t uid;
		gid_t gid;
		struct pollfd pl[2] = { { s, POLLIN, 0 }, { sa, POLLIN, 0 } };
		int c;

		if (poll(pl, 2, -1) <= 0)
			continue;
		if (pl[1].revents & POLLIN) {
			int ca = accept(sa, NULL, NULL);
			if (ca >= 0) {
				handle_agent(ca);
				close(ca);
			}
			continue;
		}
		c = accept(s, NULL, NULL);
		if (c < 0)
			continue;
		if (getpeereid(c, &uid, &gid) || uid != 0) {
			say(c, "ERROR root required\n");
			close(c);
			continue;
		}
		handle(c);
		close(c);
	}
	unlink(GXFPD_SOCK);
	unlink(GXFPD_AGENT_SOCK);
	return 0;
}

int main(int argc, char **argv)
{
	setvbuf(stdout, NULL, _IOLBF, 0);
	if (argc == 2 && !strcmp(argv[1], "daemon")) {
		if (geteuid() != 0)
			return 2;
		umask(077);
		mkdir(DB_DIR, 0700);
		write_index();
		return cmd_daemon();
	}
	if (argc < 3 || !valid_name(argv[2])) {
		fprintf(stderr, "uso: sudo %s enroll|verify|rescore <nome> [numero] | test <nome> <etichetta> <n>\n", argv[0]);
		return 2;
	}
	if (geteuid() != 0) {
		fprintf(stderr, "serve sudo\n");
		return 2;
	}
	umask(077);
	mkdir(DB_DIR, 0700);
	mkdir(RAW_DIR, 0700);
	if (!strcmp(argv[1], "enroll"))
		return cmd_enroll(argv[2], argc > 3 ? atoi(argv[3]) : 30);
	if (!strcmp(argv[1], "verify"))
		return cmd_verify(argv[2], argc > 3 ? atoi(argv[3]) : 3, NULL);
	if (!strcmp(argv[1], "test") && argc > 4)
		return cmd_verify(argv[2], atoi(argv[4]), argv[3]);
	if (!strcmp(argv[1], "enroll-app")) {
		press_timeout_ms = 60000;
		return cmd_enroll(argv[2], 30);
	}
	if (!strcmp(argv[1], "delete"))
		return cmd_delete(argv[2]);
	if (!strcmp(argv[1], "setpw"))
		return cmd_setpw(argv[2], 0);
	if (!strcmp(argv[1], "setpw-stdin"))
		return cmd_setpw(argv[2], 1);
	if (!strcmp(argv[1], "rescore"))
		return cmd_rescore(argv[2]);
	fprintf(stderr, "comando sconosciuto: %s\n", argv[1]);
	return 2;
}
