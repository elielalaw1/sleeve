#include <assert.h>
#include <string.h>
#include <stdio.h>
#include "../sketch/navigation_matrix.h"
int main() {
  assert(navigationState(24,3500,0)==3);
  assert(navigationState(24,3501,0)==1);
  assert(navigationState(0,9000,0)==0);
  assert(navigationState(24,500,4294967000U)==3);
  uint8_t guarded[106], previous[104];
  memset(previous,0,sizeof(previous));
  for(int d=0;d<8;++d) {
    memset(guarded,99,sizeof(guarded));
    drawNavigation(guarded+1,3,d,0);
    assert(guarded[0]==99 && guarded[105]==99);
    int lit=0;
    for(int i=1;i<=104;++i) { assert(guarded[i]<=5); if(guarded[i]) ++lit; }
    assert(lit>=6); assert(memcmp(previous,guarded+1,104));
    memcpy(previous,guarded+1,104);
  }
  drawNavigation(guarded+1,3,0,0); assert(guarded[1+0*13+6]==5);
  drawNavigation(guarded+1,3,2,0); assert(guarded[1+3*13+11]==5);
  drawNavigation(guarded+1,3,4,0); assert(guarded[1+6*13+6]==5);
  drawNavigation(guarded+1,3,6,0); assert(guarded[1+3*13+1]==5);
  drawNavigation(guarded+1,1,0,0); assert(guarded[1+1*13+3]==2);
  drawNavigation(guarded+1,2,0,0); assert(guarded[1+3*13+6]==5);
  drawNavigation(guarded+1,0,0,0); for(int i=1;i<=104;++i)assert(!guarded[i]);
  memset(guarded,99,sizeof(guarded));
  drawConnectedIdle(guarded+1);
  assert(guarded[0]==99 && guarded[105]==99);
  for(int i=1;i<=104;++i)assert(guarded[i]==7);
  puts("PASS full 104-pixel connected indication at maximum brightness");
  puts("PASS eight matrix arrows, tips, waiting/nearby symbols, brightness and buffer bounds");
}
