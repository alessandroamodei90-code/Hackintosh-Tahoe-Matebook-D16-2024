#include "../SmoothBacklight.cpp"
#include <sys/mman.h>
#include <pthread.h>
#include <libkern/OSCacheControl.h>
#include <stdlib.h>
#include <vector>
#include <algorithm>
#include <math.h>
extern "C" { kern_return_t SmoothBacklight_kern_start(kmod_info_t*,void*){return 0;} kern_return_t SmoothBacklight_kern_stop(kmod_info_t*,void*){return 0;} kern_return_t _start(kmod_info_t*,void*){return 0;} kern_return_t _stop(kmod_info_t*,void*){return 0;} }
static uint8_t controller[0x1000], fb[0x5000]; static pthread_mutex_t m=PTHREAD_MUTEX_INITIALIZER;
static std::vector<std::pair<uint64_t,uint32_t>> writes; static std::atomic<int> afterOff{0}; static bool slow=false; static uint32_t failWith=0;
static uint32_t hw(void*c,uint32_t v){ if(c!=controller){puts("CONTROLLER ERRATO");abort();} if(slow)usleep(rand()%3000);
 pthread_mutex_lock(&m);writes.push_back({now(),v});*(uint32_t*)(controller+0xE58)=v;pthread_mutex_unlock(&m);return failWith; }
static uint8_t*img;
extern "C" void site(void*addr,void*c,uint64_t level,void*f);
__asm__(".globl _site\n_site:\n push %rbp\n mov %rsp,%rbp\n push %r12\n push %r14\n mov %rdi,%rax\n mov %rsi,%rdi\n mov %rdx,%r14\n mov %rcx,%r12\n sub $8,%rsp\n call *%rax\n add $8,%rsp\n pop %r14\n pop %r12\n pop %rbp\n ret\n");
static void press(uint32_t v){site(img+CallSite,controller,v,fb);}
static uint32_t&power(){return *(uint32_t*)(fb+0x4284);} static uint32_t level(){return *(uint32_t*)(controller+0xE58);}
#define CHECK(x) do{ if(!(x)){printf("FALLITO riga %d: %s\n",__LINE__,#x);exit(1);} }while(0)
int main(){
 for(uint32_t x=1;x<=65535;x++){uint32_t y=Ramp::exp2q(Ramp::log2q(x));CHECK(y+2>=x&&y<=x+2);}
 // pure: every pair of levels, jittery ticks; monotonic, in range, ends on target
 for(int sl=0;sl<3;sl++)for(uint32_t a:{1u,655u,656u,9240u,40000u,65403u,65535u})for(uint32_t b:{1u,655u,700u,9240u,65403u,65535u}){Ramp::Fade f;uint64_t t=1000*Ramp::Ms;f.begin(a,t);f.retarget(b,t,(Ramp::Mode)sl);uint32_t p=a;bool ok=false;int n=0;while(!ok){t+=(1+rand()%12)*Ramp::Ms;uint32_t v=f.advance(t,b,ok);CHECK(a<=b?(v+1>=p&&v<=b+b/300+1):(v<=p+1&&v+b/300+1>=b));p=v;CHECK(++n<1000);}CHECK(p==b);CHECK(t<3000*Ramp::Ms);}
 // evenness, with the repeat intervals logged on this Mac: speed variation while held
 {const int G[]={200,216,250,350,250,219,200,400,200,216,217,250,184,251,266,167,234};double v1[2]{};for(int mode=0;mode<2;mode++){uint64_t t=1000*Ramp::Ms,t0=t;uint32_t lv=656;Ramp::Fade f;f.begin(lv,t);bool ok;double lf=log2(656),lt=lf,ls=0,x=lf;std::vector<double> sp;uint64_t next=t;int i=0;double prev=lf;
  for(;i<17||t<next;t+=10*Ramp::Ms){if(t>=next){if(i==17)break;lt=log2(lv);uint32_t nl=lv*1.25;if(mode){f.retarget(nl,t,Ramp::Held);}else{lf=x;ls=(t-t0)/1e6;lt=log2(nl);}lv=nl;next+=G[i++]*Ramp::Ms;}
   if(mode)x=log2((double)f.advance(t,lv,ok));else{double e=((t-t0)/1e6-ls)/260;x=e>=1?lt:lf+(lt-lf)*e;}
   if(i>3)sp.push_back(x-prev);prev=x;}
  double jerk=0;for(size_t k=1;k<sp.size();k++)jerk=std::max(jerk,fabs(sp[k]-sp[k-1]));double m=0,q=0;for(double d:sp)m+=d;m/=sp.size();for(double d:sp)q+=(d-m)*(d-m);v1[mode]=sqrt(q/sp.size())/m;printf("%s: variazione di velocita %.0f%%, strappo massimo %.0f%% della velocita media\n",mode?"1.2":"1.1",v1[mode]*100,jerk/m*100);}CHECK(v1[1]<v1[0]);}
 // lift: never falls, and every key notch changes the light
 for(uint32_t l=656;l<65535;l++)CHECK(Ramp::lift(l+1)>=Ramp::lift(l));CHECK(Ramp::lift(65535)==65535);
 {const double N[]={0,0.010015,0.013012,0.017033,0.022033,0.030060,0.040075,0.055105,0.076143,0.103206,0.141278,0.194379,0.267526,0.369738,0.513019,0.715426,1};uint32_t p=0;printf("passi dal minimo:");for(double v:N){uint32_t l=Ramp::lift((uint32_t)(v*65535));if(p){printf(" +%.0f%%",100.*l/p-100);CHECK(l>p*1.1);}p=l;}puts("");}
 {Ramp::Fade f;uint64_t t=1000*Ramp::Ms;f.begin(1000,t);f.retarget(1250,t,Ramp::Tap);bool ok=false;int ms=0;while(f.advance(t,1250,ok)<1223){t+=Ramp::Ms;ms++;}printf("tocco singolo: 90%% in %d ms\n",ms);}
 img=(uint8_t*)mmap(0,0x50000,PROT_READ|PROT_WRITE|PROT_EXEC,MAP_PRIVATE|MAP_ANON,-1,0); CHECK(img!=MAP_FAILED);
 config.start(); KernelPatcher p; lilu.saved(0,p,0,(uint64_t)img,0x50000); CHECK(!sb.set); // wrong driver: untouched
 memcpy(img+CallSite,siteBytes,sizeof siteBytes);memcpy(img+SetBacklightBody,bodyBytes,sizeof bodyBytes);img[0x36194]=0xC3;
 uint8_t j[12]={0x48,0xB8};uint64_t t=(uint64_t)hw;memcpy(j+2,&t,8);j[10]=0xFF;j[11]=0xE0;memcpy(img+SetBacklight,j,12);
 lilu.saved(0,p,0,(uint64_t)img,0x50000);CHECK(sb.set);
 power()=2;*(uint32_t*)(controller+0xE58)=32768;
 // key held, real levels from the log: two writes 17 ms apart every 250 ms
 {const double L[]={0.01001,0.01122,0.01338,0.01621,0.0205,0.03006,0.0391,0.0537,0.0719,0.1007,0.1413,0.1944,0.2458};*(uint32_t*)(controller+0xE58)=656;writes.clear();
 for(int i=1;i<13;i++){uint32_t a=L[i-1]*65535,b=L[i]*65535;press((a+b)/2);usleep(17000);press(b);usleep(233000);} usleep(1200000);
 double big=0;uint64_t gap=0;for(size_t i=1;i<writes.size();i++){CHECK(writes[i].second>=writes[i-1].second);big=std::max(big,(double)writes[i].second/writes[i-1].second-1);if(i+1<writes.size())gap=std::max(gap,writes[i].first-writes[i-1].first);}
 printf("tasto tenuto premuto: %zu scritture, salto massimo %.1f%% del livello, pausa massima %.0f ms\n",writes.size(),big*100,gap/1e6);CHECK(level()==(uint32_t)(L[12]*65535)&&writes.back().second==Ramp::lift(level()));}
 // slider: one request per frame
 {writes.clear();*(uint32_t*)(controller+0xE58)=2000;double worst=0;for(int i=1;i<=90;i++){uint32_t want=2000*pow(1.035,i);press(want);usleep(16600);if(i>30){pthread_mutex_lock(&m);worst=std::max(worst,(double)want/writes.back().second-1);pthread_mutex_unlock(&m);}}
 printf("cursore veloce: ritardo massimo %.0f%% del livello (un passo tasto = 25%%)\n",worst*100);usleep(900000);CHECK(writes.back().second==level());}
 for(auto d:{0u,65403u,1u}){} writes.clear();press(0);usleep(2500000);CHECK(!sb.active&&level()==655&&writes.back().second==655);for(auto&w:writes)CHECK(w.second>=655);*(uint32_t*)(controller+0xE58)=0;writes.clear();press(0);usleep(100000);CHECK(level()==655&&writes.back().second==655);*(uint32_t*)(controller+0xE58)=0;writes.assign(1,{0,0});press(20000);usleep(1500000);CHECK(writes[1].second>=655&&writes[1].second<700&&writes.back().second==20000&&level()==20000&&!sb.active);
 // panel off during a fade
 press(60000);usleep(30000);power()=0;usleep(30000);size_t n=writes.size();usleep(300000);CHECK(writes.size()==n);CHECK(level()==60000&&!sb.active);
 press(1000);usleep(400000);CHECK(writes.size()==n&&level()==60000);power()=2; // native ignores it too
 press(30000);usleep(1500000);CHECK(level()==30000&&writes.back().second==30000);
 failWith=0xE00002D8;press(50000);usleep(200000);CHECK(!sb.active&&level()==50000);failWith=0;
 slow=true;for(int r=0;r<60;r++){uint32_t last=0;for(int i=0;i<40;i++){last=(rand()%6==0)?0:1+rand()%65535;press(last);usleep(rand()%6000);}
  usleep(1800000);CHECK(!sb.active);pthread_mutex_lock(&m);uint32_t w=writes.back().second;pthread_mutex_unlock(&m);const uint32_t panel=Ramp::lift(last);last=std::max(last,655u);if(w!=panel||level()!=last){printf("giro %d: ultimo %u scritto %u campo %u\n",r,last,w,level());return 1;}}
 puts("TUTTO OK");}
