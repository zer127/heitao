#include <Arduino.h>
#include <LovyanGFX.hpp>
#include <math.h>
#include <driver/i2s.h>
#include <Wire.h>
#include <WiFi.h>
#include <WebServer.h>
#include <DNSServer.h>
#include <Preferences.h>
#include <esp_system.h>

constexpr int SCLK_PIN=7, MOSI_PIN=6, DC_PIN=5, CS_PIN=4, RST_PIN=8; //           
constexpr int ROTATION=0; //        0 1 2 3
constexpr int BL_PIN=-1; //           GPIO        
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
static bool blinking=false, demo=false;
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

// V2.1.4 AUDIO_FIX_ASCII: independent I2S buses, no change to LCD wiring.
// Audio supply must be verified against the actual module before power-on.
constexpr int MIC_WS=11, MIC_SCK=12, MIC_SD=13;
constexpr int SPK_LRCLK=16, SPK_BCLK=15, SPK_DIN=17;
constexpr int TEMP_SDA=18, TEMP_SCL=21; // reserved; connect only after confirming module
constexpr int RATE=16000;
static bool micOK=false, speakerOK=false;
static uint32_t audioStart=0, lastMic=0, lastTemp=0, lastLoud=0;
static bool toneActive=false, heard=false;
static unsigned toneSamples=0;
static float micLevel=0;
// All supplied fixed phrases in one place; reserved for the future TTS layer.
namespace Voice {
const char* const wake[]={"\u6211\u5728","\u6765\u4e86","\u5c0f\u9ed1\u5f85\u547d","\u6211\u8e0f\u9a6c\u6765\u4e86","\u5c0f\u9ed1\u5f52\u4f4d","\u5230"};
const char* const success[]={"OK\u4e86","\u597d\u7684","\u5c0f\u9ed1\u51fa\u9a6c\uff0c\u4e00\u4e2a\u9876\u4fe9","\u641e\u5b9a","\u6ca1\u95ee\u9898","Bingo"};
const char* const lightOn[]={"\u95ea\u5149\u5f39","\u706f\u5149\u5c31\u4f4d"};
const char* const lightOff[]={"\u5929\u9ed1\u8bf7\u95ed\u773c"};
const char* const pcOn[]={"\u6536\u5230","\u660e\u767d","\u5c0f\u7535\u8111\uff0c\u5feb\u9192\u9192","\u7535\u8111\uff0c\u5feb\u8d77\u5e8a","OK\u5566","ok boss","\u5f00"};
const char* const fart[]={"\u8c01\u653e\u5c41\u4e86\uff0c\u597d\u81ed","\u8bf7\u4e0d\u8981\u653e\u5c41\u6c61\u67d3\u7a7a\u6c14","\u7231\u62a4\u7a7a\u6c14\u4eba\u4eba\u6709\u8d23","\u6211\u5feb\u8981\u88ab\u718f\u6655\u4e86","\u5168\u4f53\u5c4f\u4f4f\u547c\u5438"};
const char* const fish[]={"\u5feb\u5582\u5feb\u5582\uff0c\u4e0d\u7136\u5c0f\u9c7c\u4f1a\u997f\u7684","\u5c0f\u9c7c\u5c0f\u9c7c\u5feb\u5feb\u5403"};
const char* const morning[]={"\u65e9\u4e0a\u597d","\u5c0f\u9ed1\u5411\u60a8\u62a5\u9053","\u65e9\u5b89"};
const char* const intro="\u4f60\u597d\u5440\uff0c\u6211\u53eb\u9ed1\u6843\uff0c\u4e5f\u53ef\u4ee5\u53eb\u6211\u5c0f\u9ed1\uff0c\u6211\u662f\u8fd9\u4e2a\u5bb6\u7684\u5168\u5c4b\u667a\u80fd\u7ba1\u5bb6\uff0c\u6709\u95ee\u9898\u968f\u65f6\u53eb\u6211\u54df\u3002";
const char* const family="\u5bb6\u91cc\u4ed3\u9f20\u540d\u5b57\u53eb\u5c0f\u7c73\uff0c\u522b\u540d\u5c0f\u731b\uff0c\u662f\u91cd\u8981\u5bb6\u5ead\u6210\u5458\u3002";
}
static bool audioInit(i2s_port_t port,bool rx){
  i2s_config_t c={};
  c.mode=(i2s_mode_t)(I2S_MODE_MASTER|(rx?I2S_MODE_RX:I2S_MODE_TX));
  c.sample_rate=RATE; c.bits_per_sample=I2S_BITS_PER_SAMPLE_32BIT;
  c.channel_format=I2S_CHANNEL_FMT_RIGHT_LEFT;
  c.communication_format=I2S_COMM_FORMAT_STAND_I2S;
  c.intr_alloc_flags=0; c.dma_buf_count=4; c.dma_buf_len=128;
  c.use_apll=false; c.tx_desc_auto_clear=!rx;
  i2s_pin_config_t pins={}; pins.mck_io_num=I2S_PIN_NO_CHANGE;
  pins.bck_io_num=rx?MIC_SCK:SPK_BCLK;
  pins.ws_io_num=rx?MIC_WS:SPK_LRCLK;
  pins.data_out_num=rx?I2S_PIN_NO_CHANGE:SPK_DIN;
  pins.data_in_num=rx?MIC_SD:I2S_PIN_NO_CHANGE;
  if(i2s_driver_install(port,&c,0,nullptr)!=ESP_OK)return false;
  if(i2s_set_pin(port,&pins)!=ESP_OK){i2s_driver_uninstall(port);return false;}
  if(!rx)i2s_zero_dma_buffer(port);
  return true;
}
static void startTone(){if(speakerOK){toneSamples=0;toneActive=true;}}
static void audioTick(uint32_t now){
  if(toneActive){
    int32_t out[256];
    unsigned count=min(128u,4800u-toneSamples);
    for(unsigned i=0;i<count;i++){
      unsigned t=toneSamples+i;
      float hz=t<2400?523.25f:659.25f;
      float env=min(1.0f,min(float(t)/160,float(4800-t)/160));
      int32_t v=int32_t(sinf(2*PI*hz*t/RATE)*env*40000000.0f);
      out[2*i]=out[2*i+1]=v;
    }
    size_t n=0; i2s_write(I2S_NUM_1,out,count*8,&n,0);toneSamples+=n/8;
    if(toneSamples>=4800)toneActive=false;
  }
  if(speakerOK && !toneActive){
    static const int32_t silence[256]={}; size_t written=0;
    i2s_write(I2S_NUM_1,silence,sizeof(silence),&written,0);
  }
  if(micOK){
    int32_t in[256];size_t n=0;
    if(i2s_read(I2S_NUM_0,in,sizeof(in),&n,0)==ESP_OK && n>=8){
      double sum[2]={0,0};unsigned pairs=n/8;
      for(unsigned i=0;i<pairs;i++)for(int ch=0;ch<2;ch++){double v=double(in[2*i+ch])/2147483648.0;sum[ch]+=v*v;}
      float rms=sqrt(max(sum[0],sum[1])/pairs);micLevel=0.8f*micLevel+0.2f*rms;
      if(!toneActive && now-audioStart>1500 && micLevel>0.012f){lastLoud=now;if(face==IDLE){setFace(THINK);heard=true;}}
    }
  }
  if(heard && now-lastLoud>700){heard=false;if(face==THINK)setFace(IDLE);}
  if(now-lastMic>=1000){lastMic=now;Serial.printf("MIC RMS: %.5f\n",micLevel);}
}
static uint8_t crc8(const uint8_t* p){uint8_t c=0xff;for(int i=0;i<2;i++){c^=p[i];for(int j=0;j<8;j++)c=(c&0x80)?(c<<1)^0x31:c<<1;}return c;}
static void tempTick(uint32_t now){
  if(now-lastTemp<10000)return;lastTemp=now;
  for(uint8_t addr: {uint8_t(0x44),uint8_t(0x45)}){
    Wire.beginTransmission(addr);Wire.write(0x24);Wire.write(0x00);
    if(Wire.endTransmission()!=0)continue;
    delay(16);if(Wire.requestFrom(addr,uint8_t(6))!=6)continue;
    uint8_t b[6];for(int i=0;i<6;i++)b[i]=Wire.read();
    if(crc8(b)!=b[2]||crc8(b+3)!=b[5])continue;
    float t=-45+175*((b[0]*256+b[1])/65535.0f), h=100*((b[3]*256+b[4])/65535.0f);
    Serial.printf("SHT30: %.2f C, %.2f %%RH\n",t,h);return;
  }
}
// V2.2.1: local, password-protected Wi-Fi setup. No paid services.
static WebServer portal(80);
static DNSServer dns;
static Preferences netStore;
static bool portalOn=false, joining=false, netReady=false, candidate=false;
static uint32_t joinAt=0, offlineAt=0, closeAt=0, bootHeld=0;
static bool bootHandled=false;
static String apName, apPass, wantedSSID, wantedPass, netStatus;
static String pageEscape(const String& s){
  String o; for(unsigned i=0;i<s.length();i++){char c=s[i];
    if(c=='&')o+="&amp;";else if(c=='<')o+="&lt;";else if(c=='>')o+="&gt;";else if(c=='\"')o+="&quot;";else if(c=='\'')o+="&#39;";else o+=c;
  }return o;
}
static void showPortal(){
  if(portal.client().localIP()!=WiFi.softAPIP()){portal.send(403,"text/plain","AP only");return;}
  String p=F("<!doctype html><html lang='zh-CN'><meta charset='utf-8'><meta name='viewport' content='width=device-width,initial-scale=1'><title>Heitao Wi-Fi</title><style>body{background:#f4f2fa;font:18px sans-serif;max-width:440px;margin:30px auto;padding:20px}input,button{box-sizing:border-box;width:100%;padding:12px;margin:8px 0;font-size:18px}button{background:#6447a8;color:white;border:0;border-radius:8px}</style><h2>&#40657;&#26691; Wi-Fi &#37197;&#32593;</h2><p>2.4GHz Wi-Fi</p><form method='POST' action='/save'><label>Wi-Fi &#21517;&#31216;</label><input name='ssid' required maxlength='32' autocomplete='off'><label>Wi-Fi &#23494;&#30721;</label><input name='pass' type='password' maxlength='64' autocomplete='off'><button>&#20445;&#23384;&#24182;&#36830;&#25509;</button></form><p>");
  p+=pageEscape(netStatus);p+=F("</p><a href='/'>&#21047;&#26032;&#29366;&#24577;</a></html>");portal.sendHeader("Cache-Control","no-store");portal.send(200,"text/html; charset=utf-8",p);
}
static void startJoin(const String& ssid,const String& pass,bool fresh){
  wantedSSID=ssid;wantedPass=pass;candidate=fresh;joining=true;joinAt=millis();netReady=false;closeAt=0;
  WiFi.disconnect(false,false);WiFi.begin(wantedSSID.c_str(),wantedPass.c_str());netStatus="Connecting...";
}
static void startPortal(){
  if(portalOn)return;
  WiFi.mode(WIFI_AP_STA);WiFi.softAPConfig(IPAddress(192,168,4,1),IPAddress(192,168,4,1),IPAddress(255,255,255,0));
  if(!WiFi.softAP(apName.c_str(),apPass.c_str())){Serial.println("AP failed");return;}
  dns.start(53,"*",IPAddress(192,168,4,1));portal.begin();portalOn=true;netStatus="Enter your home Wi-Fi details.";
}
static void wifiInit(){
  pinMode(0,INPUT_PULLUP);WiFi.persistent(false);WiFi.mode(WIFI_STA);WiFi.setAutoReconnect(false);
  uint64_t mac=ESP.getEfuseMac();char n[20];snprintf(n,sizeof(n),"Heitao-%04X",unsigned(mac&0xffff));apName=n;
  netStore.begin("heitao-net",false);apPass=netStore.getString("apkey","");
  if(apPass.length()!=8){char key[9];snprintf(key,sizeof(key),"%08lu",(unsigned long)(esp_random()%100000000UL));apPass=key;netStore.putString("apkey",apPass);}
  portal.on("/",HTTP_GET,showPortal);
  portal.on("/save",HTTP_POST,[](){
    if(portal.client().localIP()!=WiFi.softAPIP()){portal.send(403,"text/plain","AP only");return;}
    String s=portal.arg("ssid"),p=portal.arg("pass");
    if(s.length()==0||s.length()>32||p.length()>64||(p.length()>0&&p.length()<8)){portal.send(400,"text/plain","Invalid Wi-Fi name or password length");return;}
    portal.send(200,"text/html; charset=utf-8","<meta charset='utf-8'><meta http-equiv='refresh' content='5;url=/'><p>&#27491;&#22312;&#36830;&#25509;&#65292;&#35831;&#31561;&#24453;...</p>");startJoin(s,p,true);
  });
  portal.onNotFound([](){portal.sendHeader("Location","http://192.168.4.1/");portal.send(302,"text/plain","");});
  String s=netStore.getString("ssid","");if(s.length())startJoin(s,netStore.getString("pass",""),false);else startPortal();
}
static void wifiTick(uint32_t now){
  if(digitalRead(0)==LOW){if(!bootHeld)bootHeld=now?now:1;if(!bootHandled&&now-bootHeld>=3000){bootHandled=true;joining=false;wantedPass="";closeAt=0;WiFi.disconnect(false,false);netReady=false;startPortal();}}else{bootHeld=0;bootHandled=false;}
  if(portalOn){dns.processNextRequest();portal.handleClient();}
  now=millis();
  if(joining){
    if(WiFi.status()==WL_CONNECTED){joining=false;netReady=true;offlineAt=0;if(candidate){netStore.putString("ssid",wantedSSID);netStore.putString("pass",wantedPass);}wantedPass="";netStatus="Connected. IP: "+WiFi.localIP().toString();Serial.println(netStatus);if(portalOn)closeAt=now+8000;setFace(DONE);}
    else if(now-joinAt>=25000){joining=false;WiFi.disconnect(false,false);wantedPass="";startPortal();netStatus="Connection failed. Check 2.4GHz Wi-Fi and password.";}
  }
  if(closeAt&&(int32_t)(now-closeAt)>=0){closeAt=0;dns.stop();portal.stop();WiFi.softAPdisconnect(false);WiFi.mode(WIFI_STA);portalOn=false;setFace(IDLE);}
  if(netReady&&WiFi.status()!=WL_CONNECTED){netReady=false;offlineAt=now;}
  if(!netReady&&!joining&&!portalOn&&now-offlineAt>=5000){String s=netStore.getString("ssid","");if(s.length())startJoin(s,netStore.getString("pass",""),false);else startPortal();}
  if(netReady&&!portalOn&&face==DONE&&(int32_t)(now-entered)>1800)setFace(IDLE);
}
static void renderNetwork(){
  frame.fillScreen(BLACK);frame.setTextColor(WHITE,BLACK);frame.setTextDatum(lgfx::textdatum_t::middle_center);frame.setTextSize(2);
  if(portalOn&&!netReady){frame.drawString(joining?"Connecting...":"Wi-Fi Setup",120,55);frame.drawString(apName,120,90);frame.drawString("Key: "+apPass,120,120);frame.drawString("192.168.4.1",120,153);frame.setTextSize(1);frame.drawString("2.4GHz Wi-Fi",120,185);}
  else {frame.drawString(netReady?"Wi-Fi OK":"Connecting...",120,95);frame.setTextSize(1);if(netReady)frame.drawString(WiFi.localIP().toString(),120,135);}
  frame.setTextDatum(lgfx::textdatum_t::top_left);frame.pushSprite(0,0);
}

void setup(){
  // Hold amplifier inputs low before I2S is initialized.
  for(int pin : {SPK_DIN, SPK_BCLK, SPK_LRCLK}) { pinMode(pin, OUTPUT); digitalWrite(pin, LOW); }
  Serial.begin(115200);Serial.println("HEITAO V2.2.1 WIFI_SETUP");lcd.init();lcd.setRotation(ROTATION);lcd.fillScreen(BLACK);
  frame.setColorDepth(16);
  if(!frame.createSprite(SIZE,SIZE)){Serial.println("Framebuffer allocation failed");return;}
  setFace(IDLE);render(millis());
  speakerOK=audioInit(I2S_NUM_1,false); micOK=audioInit(I2S_NUM_0,true);
  Wire.begin(TEMP_SDA,TEMP_SCL,100000);
  Serial.printf("MIC=%d SPEAKER=%d\n",micOK,speakerOK); audioStart=millis(); startTone(); wifiInit();
}
void loop(){
  if(!frame.getBuffer()){delay(100);return;}
  uint32_t now=millis();
  audioTick(now); wifiTick(now); tempTick(now); now=millis();
  // Send 0..20 over serial to select a state; 'd' resumes demonstration.
  if(Serial.available()){String s=Serial.readStringUntil('\n');s.trim();if(s=="beep"){startTone();}else if(s=="d"){demo=true;setFace(IDLE);}else if(s.length()&&isDigit(s[0])){int f=s.toInt();if(f>=0&&f<FACE_COUNT){demo=false;setFace((Face)f);}}}
  if(demo&&now-entered>=(face==IDLE?7000u:2600u)){if(face==IDLE)setFace(demoFaces[demoIndex++%(sizeof(demoFaces)/sizeof(demoFaces[0]))]);else setFace(IDLE);}
  if(!blinking&&(int32_t)(now-nextBlink)>=0){blinking=true;blinkStart=now;}
  if(now-lastFrame>=110){lastFrame=now;if(portalOn||joining)renderNetwork();else render(now);}
  delay(1);
}
