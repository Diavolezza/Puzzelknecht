#!/usr/bin/env python3
"""Vorbild für PosterOutline.corners und PosterOutline.innerFrame (PuzzleknechtCore): Poster bzw. Schachtel
finden und darin den Rahmen um das Puzzlebild (z. B. eine weiße Linie). Zeigt das Ergebnis als Bild.

Aufruf: python3 prototyp/rahmen.py FOTO [FOTO …]  → schreibt FOTO-rahmen.jpg daneben
Rot: Poster (Farbabstand zum Tisch), Grün: innerer Rahmen innerhalb des Posters,
Gelb: innerer Rahmen im ganzen Foto gesucht (Rückfall, wenn das Poster nicht gefunden wird).
"""
import sys
import cv2
import numpy as np

def lab(img):
    l = cv2.cvtColor(img.astype(np.float32)/255, cv2.COLOR_BGR2Lab); return l
def table_colors(px, k=4):
    px=px.astype(np.float32)
    _,lbl,c=cv2.kmeans(px,k,None,(cv2.TERM_CRITERIA_MAX_ITER,20,0),1,cv2.KMEANS_PP_CENTERS)
    keep=[c[i] for i in range(k) if (lbl==i).mean()>=0.05]
    return np.array(keep)
def current(img, ws=600):
    h,w=img.shape[:2]; s=ws/max(h,w); sm=cv2.GaussianBlur(cv2.resize(img,(int(w*s),int(h*s)),interpolation=cv2.INTER_AREA),(0,0),1)
    L=lab(sm); H,W=L.shape[:2]; b=max(4,int(0.015*min(W,H)))
    bm=np.zeros((H,W),bool); bm[:b]=bm[-b:]=True; bm[:,:b]=bm[:,-b:]=True
    cent=table_colors(L[bm])
    d=np.min(np.linalg.norm(L[:,:,None,:]-cent[None,None],axis=3),axis=2)
    thr=max(15,2.5*np.median(d[bm]))
    m=(d>thr).astype(np.uint8)
    k=max(5,int(0.02*min(W,H))|1); ker=np.ones((k,k),np.uint8)
    m=cv2.morphologyEx(m,cv2.MORPH_CLOSE,ker); m=cv2.morphologyEx(m,cv2.MORPH_OPEN,ker)
    n,lb,st,_=cv2.connectedComponentsWithStats(m,connectivity=4)
    big=1+np.argmax(st[1:,4]); comp=(lb==big)
    ys,xs=np.nonzero(comp); 
    tl=np.argmin(xs+ys); br=np.argmax(xs+ys); tr=np.argmax(xs-ys); bl=np.argmin(xs-ys)
    q=np.array([[xs[i],ys[i]] for i in (tl,tr,br,bl)],np.float32)/s
    return q, comp, thr, s


def inner_frame(img, quad, R=800, band=0.25, strips=24):
    w1=np.linalg.norm(quad[1]-quad[0]); w2=np.linalg.norm(quad[2]-quad[3])
    h1=np.linalg.norm(quad[3]-quad[0]); h2=np.linalg.norm(quad[2]-quad[1])
    ar=(w1+w2)/(h1+h2); W,H=(R,int(R/ar)) if ar>=1 else (int(R*ar),R)
    M=cv2.getPerspectiveTransform(quad.astype(np.float32),np.float32([[0,0],[W,0],[W,H],[0,H]]))
    rect=cv2.warpPerspective(img,M,(W,H),flags=cv2.INTER_AREA)
    L=cv2.GaussianBlur(cv2.cvtColor(rect.astype(np.float32)/255,cv2.COLOR_BGR2Lab),(0,0),1.2)
    gy=np.sqrt(sum(cv2.Sobel(L[:,:,c],cv2.CV_64F,0,1,ksize=3)**2 for c in range(3)))
    gx=np.sqrt(sum(cv2.Sobel(L[:,:,c],cv2.CV_64F,1,0,ksize=3)**2 for c in range(3)))
    lines={}; info={}
    for side in ('top','bottom','left','right'):
        horiz=side in('top','bottom'); g=gy if horiz else gx; n=H if horiz else W; m=W if horiz else H
        e=max(2,int(0.02*n)); near=side in('top','left')
        lo,hi=(e,int(band*n)) if near else (int((1-band)*n),n-e)
        cands=[]  # per strip: list of (t,v,ratio)
        for k in range(strips):
            a=int(m*(0.1+0.8*k/strips)); b=int(m*(0.1+0.8*(k+1)/strips))
            prof=(g[lo:hi,a:b].mean(axis=1) if horiz else g[a:b,lo:hi].mean(axis=0))
            med=max(np.median(prof),1e-6); mx=prof.max(); c=[]
            for v in range(len(prof)):
                if prof[v]>=0.4*mx and prof[v]==prof[max(0,v-3):v+4].max(): c.append(((a+b)/2, lo+v, prof[v]/med))
            c.sort(key=lambda x:-x[2]); cands.append(c[:3])
        tol=0.006*n; flat=[(k,)+p for k,c in enumerate(cands) for p in c]
        found=[]
        for i in range(len(flat)):
            for j in range(i+1,len(flat)):
                if flat[i][0]==flat[j][0]: continue
                (_,t1,v1,_),(_,t2,v2,_)=flat[i],flat[j]
                A=(v2-v1)/(t2-t1)
                if abs(A)>0.05: continue
                B=v1-A*t1; match=[]
                for c in cands:
                    d=[(abs(v-(A*t+B)),(t,v,r)) for t,v,r in c]
                    if d:
                        dm,p=min(d)
                        if dm<tol: match.append(p)
                found.append((len(match), A*(m/2)+B, match, A))
        if not found: info[side]='nosupport'; return None,info
        top=max(f[0] for f in found)
        ok=[f for f in found if f[0]>=max(0.6*strips, 0.75*top)]
        if not ok: info[side]='nosupport'; return None,info
        pos=lambda f: f[1] if near else -f[1]
        inner=max(pos(f) for f in ok)
        cluster=[f for f in ok if inner-pos(f)<2*tol]
        f=max(cluster,key=lambda f:(f[0], -abs(f[3])))
        best=(None,f[2])
        match=np.array(best[1]); A,B=np.polyfit(match[:,0],match[:,1],1)
        ratio=np.median(match[:,2]); info[side]=(len(match),round(float(ratio),1),round(B/n,3))
        if ratio<3: return None,info
        lines[side]=(A,B)
    def X(h,v):
        ah,bh=lines[h]; av,bv=lines[v]; y=(ah*bv+bh)/(1-ah*av); return [av*y+bv,y]
    q=np.float32([X('top','left'),X('top','right'),X('bottom','right'),X('bottom','left')])
    area=cv2.contourArea(q)/(W*H); info['area']=round(area,2)
    if area<0.35: return None,info
    return cv2.perspectiveTransform(q[None],np.linalg.inv(M))[0],info

if __name__ == "__main__":
    for path in sys.argv[1:]:
        img = cv2.imread(path)
        h, w = img.shape[:2]
        outer = current(img)[0]
        whole = np.float32([[0, 0], [w, 0], [w, h], [0, h]])
        vis = img.copy()
        cv2.polylines(vis, [outer.astype(np.int32)], True, (0, 0, 255), 6)
        for quad, colour in ((outer, (0, 255, 0)), (whole, (0, 255, 255))):
            q, info = inner_frame(img, quad)
            print(path, "Poster" if quad is outer else "ganzes Foto", info)
            if q is not None:
                cv2.polylines(vis, [q.astype(np.int32)], True, colour, 4)
        cv2.imwrite(path.rsplit(".", 1)[0] + "-rahmen.jpg", vis)
