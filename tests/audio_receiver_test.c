/* Exercises the inherited receiver with synthetic transport frames, no console. */
#include <chiaki/session.h>
#include <chiaki/audioreceiver.h>
#include <assert.h>
#include <stdio.h>
#include <string.h>
static unsigned seen[32],count;
static void receive(uint8_t *buf,size_t size,void *user){
 (void)user;assert(count<32);seen[count++]=buf&&size?buf[0]:999;
}
static void packet(ChiakiAudioReceiver *r,uint16_t index,uint8_t value){
 ChiakiTakionAVPacket p={0};p.codec=5;p.frame_index=index;
 p.units_in_frame_fec=(1<<8)|1;p.units_in_frame_total=1;p.data=&value;p.data_size=1;
 chiaki_audio_receiver_av_packet(r,&p);
}
static void setup(ChiakiAudioReceiver *r,ChiakiSession *s){
 memset(s,0,sizeof(*s));s->audio_sink.frame_cb=receive;
 assert(chiaki_audio_receiver_init(r,s,NULL)==CHIAKI_ERR_SUCCESS);count=0;
}
int main(void){
 ChiakiAudioReceiver r;ChiakiSession s;setup(&r,&s);
 packet(&r,100,100);packet(&r,102,102);assert(count==0);packet(&r,101,101);
 assert(count==3 && seen[0]==100 && seen[1]==101 && seen[2]==102);
 packet(&r,102,102);assert(count==3);
 packet(&r,104,104);assert(count==3);packet(&r,105,105);assert(count==3);
 packet(&r,106,106);assert(count==7 && seen[3]==999 && seen[4]==104 && seen[6]==106);
 chiaki_audio_receiver_fini(&r);
 setup(&r,&s);packet(&r,65534,1);packet(&r,0,3);packet(&r,65535,2);
 assert(count==3 && seen[0]==1 && seen[1]==2 && seen[2]==3);
 chiaki_audio_receiver_fini(&r);
 puts("Audio receiver tests passed: reordering, duplicate suppression, gap lookahead, concealment, 16-bit sequence wrap");
 return 0;
}
