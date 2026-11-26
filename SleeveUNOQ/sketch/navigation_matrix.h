#pragma once
#include <stdint.h>
#include <stdlib.h>

inline void drawConnectedIdle(uint8_t* pixels) {
  for(int i=0;i<104;++i) pixels[i]=7;
}

inline int navigationState(int command, uint32_t now, uint32_t receivedAt) {
  const int state=command/8;
  return state && uint32_t(now-receivedAt)>3500U ? 1 : state;
}

inline void navLine(uint8_t* pixels, int x, int y, int tx, int ty, uint8_t value) {
  int dx = abs(tx-x), sx = x<tx ? 1 : -1, dy = -abs(ty-y), sy = y<ty ? 1 : -1, error=dx+dy;
  for (;;) {
    if (x>=0 && x<13 && y>=0 && y<8) pixels[y*13+x]=value;
    if (x==tx && y==ty) break;
    const int twice=2*error;
    if (twice>=dy) { error+=dy; x+=sx; }
    if (twice<=dx) { error+=dx; y+=sy; }
  }
}
inline void drawNavigation(uint8_t* pixels, int state, int direction, unsigned long now) {
  for (int i=0;i<104;++i) pixels[i]=0;
  if (state==3) {
    const int vx[8]={0,1,1,1,0,-1,-1,-1}, vy[8]={-1,-1,0,1,1,1,0,-1};
    const int dx=vx[direction&7],dy=vy[direction&7];
    const int x=6+dx*(dy==0?5:3),y=3+dy*3;
    navLine(pixels,6-dx*3,3-dy*3,x,y,5);
    navLine(pixels,x,y,x-dx*2-dy*2,y-dy*2+dx*2,5);
    navLine(pixels,x,y,x-dx*2+dy*2,y-dy*2-dx*2,5);
  } else if (state==2) {
    for(int y=0;y<8;++y) for(int x=0;x<13;++x)
      if(abs(x-6)+abs(y-3)==3) pixels[y*13+x]=((now/600)%2)?5:3;
    pixels[3*13+6]=5;
  } else if(state==1) {
    // Hourglass: waiting, never a directional arrow.
    navLine(pixels,3,1,9,1,2); navLine(pixels,3,6,9,6,2);
    navLine(pixels,3,1,9,6,2); navLine(pixels,9,1,3,6,2);
  }
}
