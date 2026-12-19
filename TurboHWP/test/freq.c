// Frequenza reale per tipo di core: 5M add dipendenti (1 ciclo l'uno), scartando le finestre in cui il thread cambia CPU.
#include <cpuid.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <stdint.h>
static double now(){return clock_gettime_nsec_np(CLOCK_UPTIME_RAW)/1e9;}
static double dur;typedef struct{double f[40000];unsigned char t[40000];int n;}R;
static void who(int*t,int*id){unsigned a,b,c,d;__cpuid_count(0x1a,0,a,b,c,d);*t=a>>24;__cpuid_count(0xb,0,a,b,c,d);*id=d&255;}
static void*w(void*v){R*r=v;double e=now()+dur;uint64_t x=3;while(now()<e&&r->n<40000){int t,i,t2,i2;who(&t,&i);double a=now();
 for(int k=0;k<50000;k++)__asm__ volatile(".rept 100\nadd %0,%0\n.endr":"+r"(x));
 double b=now();who(&t2,&i2);if(i==i2){r->f[r->n]=5e6/(b-a)/1e9;r->t[r->n++]=t;}}return 0;}
static int c(const void*a,const void*b){double x=*(double*)a-*(double*)b;return x<0?-1:x>0;}
int main(int ac,char**av){int t=atoi(av[1]);dur=atof(av[2]);pthread_t p[64];R*r=calloc(t,sizeof(R));for(int i=0;i<t;i++)pthread_create(p+i,0,w,r+i);for(int i=0;i<t;i++)pthread_join(p[i],0);
 for(int ty=0x20;ty<=0x40;ty+=0x20){double*z=malloc(8L*40000*t);int n=0;for(int i=0;i<t;i++)for(int k=0;k<r[i].n;k++)if(r[i].t[k]==ty)z[n++]=r[i].f[k];
  if(n<50)continue;qsort(z,n,8,c);printf("%2d thread | core %s | mediana %.2f  p95 %.2f  max %.2f GHz | %d campioni\n",t,ty==0x40?"P":"E",z[n/2],z[(int)(n*.95)],z[n-1],n);}}
