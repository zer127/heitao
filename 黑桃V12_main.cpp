#include <Arduino.h>
#include <LovyanGFX.hpp>
#include <math.h>

constexpr int SCLK_PIN=7, MOSI_PIN=6, DC_PIN=5, CS_PIN=4, RST_PIN=8; // 按最初明确提供的接线
constexpr int ROTATION=0; // 屏幕安装方向：0、1、2、3
constexpr int BL_PIN=-1; // 背光已接电源；如接 GPIO 则填写实际编号
constexpr bool INVERT=true;
constexpr int SIZE=240;
constexpr uint16_t WHITE=0xffff, BLACK=0x0000;
class Screen : public lgfx::LGFX_Device {
  lgfx::Panel_GC9A01 panel;
  lgfx::Bus_SPI bus;
public:
  Screen() {
    auto b=bus.config();
    b.spi_host=SPI2_HOST; b.spi_mode=0;
    b.freq_write=10000000; b.freq_read=8000000;
    b.spi_3wire=true; b.use_lock=true; b.dma_channel=SPI_DMA_CH_AUTO;
    b.pin_sclk=SCLK_PIN; b.pin_mosi=MOSI_PIN; b.pin_miso=-1; b.pin_dc=DC_PIN;
    bus.config(b); panel.setBus(&bus);
    auto p=panel.config();
    p.pin_cs=CS_PIN; p.pin_rst=RST_PIN; p.pin_busy=-1;
    p.memory_width=SIZE; p.memory_height=SIZE; p.panel_width=SIZE; p.panel_height=SIZE;
    p.offset_x=0; p.offset_y=0; p.offset_rotation=0;
    p.readable=false; p.invert=INVERT; p.rgb_order=false; p.dlen_16bit=false; p.bus_shared=false;
    panel.config(p); setPanel(&panel);
  }
};
Screen lcd;

// V1.2: approved reference-inspired face, no visible border.
// All rendering is performed off-screen, then transferred synchronously.
static lgfx::LGFX_Sprite frame(&lcd);
enum Face : uint8_t { IDLE, BLINK, HAPPY, SMILE, SURPRISE, THINK, CONFUSED, ANGRY, SAD, SHY, EXCITED, LOVE, SPARKLE, MUSIC, PROCESS, WORK, LOAD, DONE, WARNING, TIRED, SLEEP, FACE_COUNT };
static Face face=IDLE;
static uint32_t entered=0, lastFrame=0, nextBlink=0, blinkStart=0;
static bool blinking=false, demo=true;
static uint8_t demoIndex=0;
static constexpr uint16_t PURPLE=0xB39C, PINK=0xFC95;
static const Face demoFaces[]={HAPPY,SMILE,SURPRISE,THINK,CONFUSED,ANGRY,SAD,SHY,EXCITED,LOVE,SPARKLE,MUSIC,PROCESS,WORK,LOAD,DONE,WARNING,TIRED,SLEEP};
static void line(int x,int y,int x2,int y2,int thick=5,uint16_t c=WHITE){
  int n=max(abs(x2-x),abs(y2-y));
  for(int i=0;i<=n;i++) frame.fillCircle(x+(x2-x)*i/max(1,n),y+(y2-y)*i/max(1,n),thick/2,c);
}
static void curve(int x,int y,int w,int h,bool up){
  for(int i=-w;i<=w;i++) {float k=float(i)/w;frame.fillCircle(x+i,y+int((up?-1:1)*h*(1-k*k)),5,WHITE);}
}
static void pill(int x,int y,int w,int h){ h=max(4,h); w=max(4,w); frame.fillRoundRect(x-w/2,y-h/2,w,h,min(w,h)/2,WHITE); }
static void heart(int x,int y){frame.fillCircle(x-10,y-7,13,WHITE);frame.fillCircle(x+10,y-7,13,WHITE);frame.fillTriangle(x-22,y-5,x+22,y-5,x,y+24,WHITE);}
static void star(int x,int y){frame.fillTriangle(x,y-27,x-8,y,x+8,y,WHITE);frame.fillTriangle(x,y+27,x-8,y,x+8,y,WHITE);frame.fillTriangle(x-23,y,x,y-8,x,y+8,WHITE);frame.fillTriangle(x+23,y,x,y-8,x,y+8,WHITE);}
// Public state interface for future voice/home automation modules.
void setFace(Face f){if(f>=FACE_COUNT)return;face=f;entered=millis();blinking=false;nextBlink=entered+2500;}
static void render(uint32_t now){
  const bool purple=face>=PROCESS&&face<=WARNING;
  const uint16_t bg=purple?PURPLE:BLACK;
  frame.fillScreen(bg);
  float age=(now-entered)*0.001f;
  float open=1.0f;
  if(blinking){uint32_t t=now-blinkStart;if(t>=240){blinking=false;nextBlink=now+uint32_t(random(2400,5000));}else open=1.0f-0.93f*sinf(PI*t/240.0f);}
  if(face==BLINK)open=0.08f;
  int shift=(face==THINK)?int(8*sinf(age*2)):0;
  int y=103+int(2*sinf(age*2));
  int h=int(64*open),w=35;
  if(face==SURPRISE){h=int(72*open);w=38;}
  if(face==TIRED||face==SLEEP){curve(77,110,18,9,false);curve(163,110,18,9,false);}
  else if(face==HAPPY||face==MUSIC){curve(77,110,25,16,true);curve(163,110,25,16,true);}
  else if(face==LOVE){heart(77,105);heart(163,105);}
  else if(face==SPARKLE){star(77,105);star(163,105);}
  else if(face==EXCITED){line(57,88,94,105,10);line(94,105,57,122,10);line(183,88,146,105,10);line(146,105,183,122,10);}
  else if(face==ANGRY||face==SAD){for(int i=0;i<2;i++){int x=i?163:77;frame.fillCircle(x,111,22,WHITE);int slope=(face==ANGRY?1:-1)*(i?-1:1);frame.fillTriangle(x-25,75,x+25,75,x-25,103-14*slope,bg);frame.fillTriangle(x+25,75,x+25,103+14*slope,x-25,103-14*slope,bg);}}
  else if(face==PROCESS){for(int i=0;i<8;i++){float a=i*PI/4;int r=(i==int(age*8)%8)?9:5;frame.fillCircle(120+int(48*cosf(a)),120+int(48*sinf(a)),r,WHITE);}}
  else if(face==WARNING){line(120,50,65,155,9);line(65,155,175,155,9);line(175,155,120,50,9);pill(120,105,9,34);frame.fillCircle(120,136,5,WHITE);}
  else {pill(77+shift,y,w,h);pill(163+shift,y,w,h);}
  if(face==SMILE||face==SHY)curve(120,158,15,9,false);
  if(face==SURPRISE)frame.fillCircle(120,162,11,WHITE);
  if(face==SHY){frame.fillEllipse(49,144,14,6,PINK);frame.fillEllipse(191,144,14,6,PINK);}
  if(face==CONFUSED){curve(186,48,9,10,true);line(195,48,186,59);frame.fillCircle(186,70,3,WHITE);}
  if(face==MUSIC){line(185,48,185,73);line(185,48,199,56);frame.fillCircle(178,74,8,WHITE);}
  if(face==TIRED){line(181,50,195,50);line(195,50,181,62);line(181,62,195,62);}
  if(face==WORK){frame.fillRoundRect(76,147,88,43,5,WHITE);frame.fillRect(82,153,76,29,bg);line(68,190,172,190,5);}
  if(face==LOAD){frame.fillRoundRect(67,153,106,16,8,WHITE);frame.fillRoundRect(71,157,98,8,4,bg);frame.fillRoundRect(71,157,8+int(90*fmodf(age,2)/2),8,4,WHITE);}
  if(face==DONE){line(100,158,115,173,8);line(115,173,145,143,8);}
  // Blocking sprite transfer; no DMA buffer reuse or partial scanline writes.
  frame.pushSprite(0,0);
}
void setup(){
  Serial.begin(115200);lcd.init();lcd.setRotation(ROTATION);lcd.fillScreen(BLACK);
  frame.setColorDepth(16);
  if(!frame.createSprite(SIZE,SIZE)){Serial.println("Framebuffer allocation failed");return;}
  setFace(IDLE);render(millis());
}
void loop(){
  if(!frame.getBuffer()){delay(100);return;}
  uint32_t now=millis();
  // Send 0..20 over serial to select a state; 'd' resumes demonstration.
  if(Serial.available()){String s=Serial.readStringUntil('\n');s.trim();if(s=="d"){demo=true;setFace(IDLE);}else if(s.length()&&isDigit(s[0])){int f=s.toInt();if(f>=0&&f<FACE_COUNT){demo=false;setFace((Face)f);}}}
  if(demo&&now-entered>=(face==IDLE?7000u:2600u)){if(face==IDLE)setFace(demoFaces[demoIndex++%(sizeof(demoFaces)/sizeof(demoFaces[0]))]);else setFace(IDLE);}
  if(!blinking&&(int32_t)(now-nextBlink)>=0){blinking=true;blinkStart=now;}
  if(now-lastFrame>=110){lastFrame=now;render(now);}
  delay(1);
}
