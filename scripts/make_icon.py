#!/usr/bin/env python3
"""生成 1024 图标：奶油底 + 橙色日历 + 白色圆点班次标记，标准库实现。"""
import struct, zlib, os
SIZE=1024
OUT=os.path.join(os.path.dirname(__file__),"..","ShiftReminder/Assets.xcassets/AppIcon.appiconset/icon-1024.png")
def in_round_rect(x,y,x0,y0,x1,y1,r):
    if x<x0 or x>x1 or y<y0 or y>y1: return False
    cx=min(max(x,x0+r),x1-r); cy=min(max(y,y0+r),y1-r)
    return (x-cx)**2+(y-cy)**2<=r*r or (x0+r<=x<=x1-r) or (y0+r<=y<=y1-r)
def main():
    rows=[]
    dots=[(380,560),(512,560),(644,560),(380,700),(512,700),(644,700)]
    for y in range(SIZE):
        row=bytearray([0])
        for x in range(SIZE):
            r,g,b=255,248,237
            if in_round_rect(x,y,212,252,812,812,90):
                r,g,b=255,255,255
            if in_round_rect(x,y,212,252,812,440,90) and y<=440:
                r,g,b=245,158,11
            for dx,dy in dots:
                if (x-dx)**2+(y-dy)**2<55**2:
                    r,g,b=(245,158,11) if (dx+dy)%3 else (92,107,199)
            row+=bytes((r,g,b))
        rows.append(bytes(row))
    raw=b"".join(rows)
    def chunk(tag,data):
        c=struct.pack(">I",len(data))+tag+data
        return c+struct.pack(">I",zlib.crc32(tag+data)&0xFFFFFFFF)
    png=b"\x89PNG\r\n\x1a\n"
    png+=chunk(b"IHDR",struct.pack(">IIBBBBB",SIZE,SIZE,8,2,0,0,0))
    png+=chunk(b"IDAT",zlib.compress(raw,6))
    png+=chunk(b"IEND",b"")
    os.makedirs(os.path.dirname(OUT),exist_ok=True)
    open(OUT,"wb").write(png)
    print("icon written",OUT)
if __name__=="__main__":
    main()
