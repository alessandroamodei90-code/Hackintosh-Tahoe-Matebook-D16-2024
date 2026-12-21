// Legge il sensore di luce (AppleLMUController) due volte al secondo. Uso: leggi-sensore [secondi]
#include <IOKit/IOKitLib.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <unistd.h>
int main(int ac,char**av){
  int sec=ac>1?atoi(av[1]):30; setvbuf(stdout,0,_IOLBF,0);
  io_service_t s=IOServiceGetMatchingService(0,IOServiceMatching("AppleLMUController"));
  if(!s){puts("sensore non presente");return 1;}
  io_connect_t c=0; kern_return_t r=IOServiceOpen(s,mach_task_self(),0,&c); if(r){printf("errore apertura %x\n",r);return 1;}
  for(int i=0;i<sec*2;i++){ uint64_t o[2]={0}; uint32_t n=2; r=IOConnectCallScalarMethod(c,0,0,0,o,&n);
    time_t t=time(0); char b[16]; strftime(b,16,"%H:%M:%S",localtime(&t)); printf("%s esito %x valori %llu %llu\n",b,r,o[0],o[1]); usleep(500000);}
}
