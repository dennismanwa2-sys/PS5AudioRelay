/* Offline native bridge lifecycle check. Never starts a stream or contacts PSN. */
#include "TPPlayCore.h"
static void event(int type,int value,const char *message,void *user){(void)type;(void)value;(void)message;(void)user;}
static bool video(const uint8_t *bytes,size_t count,void *user){(void)bytes;(void)count;(void)user;return true;}
static void settings(uint32_t channels,uint32_t rate,void *user){(void)channels;(void)rate;(void)user;}
static void frame(const int16_t *samples,size_t count,void *user){(void)samples;(void)count;(void)user;}
bool relay_core_self_test(void){
 if(!relay_core_abi_compatible())return false;
 uint8_t dummy[16]={0};int error=0;
 TPPlaySession *session=tp_play_session_create(true,"127.0.0.1",dummy,16,dummy,16,
  640,360,30,1000,0,event,video,settings,frame,NULL,&error);
 if(!session)return false;
 tp_play_session_destroy(session);return error==0;
}
