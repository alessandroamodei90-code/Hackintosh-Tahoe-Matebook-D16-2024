/*
 * gxfp_tune — taratura offline del confronto sulle immagini salvate (nessun sensore).
 *   sudo gxfp_tune <nome>
 * Registrazione: il gruppo raccolta/<nome>-reg-<ora>-NN.pgm più recente con almeno 20 immagini.
 * Prove buone:   raccolta/<nome>-ver-*.pgm e raccolta/<nome>-test-stesso-*.pgm
 * Prove intruse: raccolta/<nome>-test-altro-*.pgm
 * Per ogni combinazione di parametri: soglia minima che respinge tutte le intruse
 * (massimo intruso + 1, almeno 5) e quante prove buone passano.
 */
#include "goodix_sift.h"

#include <glob.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

extern int sigfm_fast_threshold, sigfm_max_kp, sigfm_topk;
extern float sigfm_ratio_test, sigfm_ransac_tol;
extern int gx_preprocess;

#define RAW "/var/db/gxfp/raccolta/"
#define MAXF 128

typedef struct { int w, h; double *px; } Img;

static int load(const char *path, Img *im)
{
	FILE *f = fopen(path, "rb");
	int w, h, mx, c;

	if (!f)
		return -1;
	if (fscanf(f, "P5 %d %d %d", &w, &h, &mx) != 3 || mx != 4095) {
		fclose(f);
		return -1;
	}
	fgetc(f);
	im->w = w;
	im->h = h;
	im->px = malloc(sizeof(double) * w * h);
	for (int i = 0; i < w * h; i++) {
		c = fgetc(f);
		im->px[i] = (c << 8) | fgetc(f);
	}
	fclose(f);
	return 0;
}

static int collect(const char *pat, Img *out, int max)
{
	glob_t g;
	int n = 0;

	if (glob(pat, 0, NULL, &g) != 0)
		return 0;
	for (size_t i = 0; i < g.gl_pathc && n < max; i++)
		if (load(g.gl_pathv[i], &out[n]) == 0)
			n++;
	globfree(&g);
	return n;
}

/* newest enrollment group with >= 20 images */
static int collect_enroll(const char *name, Img *out)
{
	char pat[256], best[64] = "";
	glob_t g;

	snprintf(pat, sizeof(pat), RAW "%s-reg-*-01.pgm", name);
	if (glob(pat, 0, NULL, &g) != 0)
		return 0;
	for (size_t i = 0; i < g.gl_pathc; i++) {
		char ts[64], p2[256];
		glob_t g2;
		const char *b = strrchr(g.gl_pathv[i], '/') + 1 + strlen(name) + 5;

		snprintf(ts, sizeof(ts), "%.15s", b);
		snprintf(p2, sizeof(p2), RAW "%s-reg-%s-*.pgm", name, ts);
		if (glob(p2, 0, NULL, &g2) == 0) {
			if (g2.gl_pathc >= 20 && strcmp(ts, best) > 0)
				strcpy(best, ts);
			globfree(&g2);
		}
	}
	globfree(&g);
	if (!best[0])
		return 0;
	printf("registrazione usata: %s-reg-%s\n", name, best);
	snprintf(pat, sizeof(pat), RAW "%s-reg-%s-*.pgm", name, best);
	return collect(pat, out, MAXF);
}

static void feats(Img *im, int n, GxSiftFeatures **f)
{
	for (int i = 0; i < n; i++)
		f[i] = gx_sift_extract(im[i].px, im[i].w, im[i].h);
}

static void freef(GxSiftFeatures **f, int n)
{
	for (int i = 0; i < n; i++)
		if (f[i])
			gx_sift_free(f[i]);
}

static int best_of(GxSiftFeatures **views, int nv, GxSiftFeatures *p)
{
	int b = 0;

	for (int i = 0; p && i < nv; i++) {
		int s = views[i] ? gx_sift_match(p, views[i]) : 0;
		if (s > b)
			b = s;
	}
	return b;
}

int main(int argc, char **argv)
{
	static Img reg[MAXF], gen[MAXF], imp[MAXF];
	static GxSiftFeatures *fr[MAXF], *fg[MAXF], *fi[MAXF];
	char pat[256];
	int nr, ng = 0, ni;
	const char *name = argc > 1 ? argv[1] : "indice";
	static const int kps[][2] = { {128, 0}, {128, 1}, {256, 1}, {400, 1} };
	static const float ratios[] = { 0.80f, 0.85f, 0.90f };
	static const int fasts[] = { 10, 6 };
	static const float tols[] = { 2.0f, 3.0f };
	static const char *pres[] = { "nitido", "niente", "CLAHE", "CLAHE+nitido" };

	setvbuf(stdout, NULL, _IOLBF, 0);
	nr = collect_enroll(name, reg);
	snprintf(pat, sizeof(pat), RAW "%s-ver-*.pgm", name);
	ng += collect(pat, gen + ng, MAXF - ng);
	snprintf(pat, sizeof(pat), RAW "%s-test-stesso-*.pgm", name);
	ng += collect(pat, gen + ng, MAXF - ng);
	snprintf(pat, sizeof(pat), RAW "%s-test-altro-*.pgm", name);
	ni = collect(pat, imp, MAXF);
	printf("immagini: %d registrazione, %d stesso dito, %d altro dito\n", nr, ng, ni);
	if (nr < 4 || ng < 1 || ni < 1)
		return 1;

	printf("\n%-5s %-4s %-5s %-4s %-4s %-13s | %-6s %-7s | buone (punteggi)  //  intruse (punteggi)\n",
	       "punti", "top", "ratio", "fast", "tol", "pre", "soglia", "passano");
	for (size_t a = 0; a < sizeof(kps) / sizeof(kps[0]); a++)
	for (size_t p = 0; p < 4; p++)
	for (size_t f = 0; f < 2; f++)
	for (size_t r = 0; r < 3; r++)
	for (size_t t = 0; t < 2; t++) {
		int sg[MAXF], si[MAXF], maxi = 0, thr, pass = 0;

		sigfm_max_kp = kps[a][0];
		sigfm_topk = kps[a][1];
		gx_preprocess = (int)p;
		sigfm_fast_threshold = fasts[f];
		sigfm_ratio_test = ratios[r];
		sigfm_ransac_tol = tols[t];
		/* features depend on kp/pre/fast only, matching on ratio/tol: re-extract every time, simple */
		feats(reg, nr, fr);
		feats(gen, ng, fg);
		feats(imp, ni, fi);
		for (int i = 0; i < ni; i++) {
			si[i] = best_of(fr, nr, fi[i]);
			if (si[i] > maxi)
				maxi = si[i];
		}
		thr = maxi + 1 < 5 ? 5 : maxi + 1;
		for (int i = 0; i < ng; i++) {
			sg[i] = best_of(fr, nr, fg[i]);
			pass += sg[i] >= thr;
		}
		printf("%-5d %-4s %-5.2f %-4d %-4.0f %-13s | %-6d %2d/%-4d |", kps[a][0],
		       kps[a][1] ? "si" : "no", sigfm_ratio_test, sigfm_fast_threshold,
		       sigfm_ransac_tol, pres[p], thr, pass, ng);
		for (int i = 0; i < ng; i++)
			printf(" %d", sg[i]);
		printf("  //");
		for (int i = 0; i < ni; i++)
			printf(" %d", si[i]);
		printf("\n");
		freef(fr, nr);
		freef(fg, ng);
		freef(fi, ni);
	}
	return 0;
}
