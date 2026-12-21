import { createHash } from 'node:crypto';
import type { NextFunction, Request, Response } from 'express';

// Phase A anti-spam/bots: fixed-window in-memory limiter (Render free = 1
// instance; move to a shared store if scaling). Keys are hashed, abuse is
// logged without personal data in clear.
type Bucket={count:number;resetAt:number;bytes:number};
const buckets=new Map<string,Bucket>();
const hash=(s:string)=>createHash('sha256').update(s).digest('hex').slice(0,16);
export function abuseLog(route:string,req:Request,limit:string){
  console.warn(JSON.stringify({event:'rate_limit',route,limit,ipHash:hash(req.ip||'unknown'),accountHash:req.headers.authorization?hash(req.headers.authorization):null,at:new Date().toISOString()}));
}
function check(key:string,limit:number,windowMs:number,bytes=0,byteLimit=0){
  const now=Date.now(); let b=buckets.get(key);
  if(!b||b.resetAt<=now){b={count:0,resetAt:now+windowMs,bytes:0};buckets.set(key,b);}
  if(b.count>=limit||(byteLimit&&b.bytes+bytes>byteLimit)) return Math.max(1,Math.ceil((b.resetAt-now)/1000));
  b.count++; b.bytes+=bytes; return 0;
}
export function rateLimit(name:string,limit:number,windowMs:number,keyBy:'ip'|'account'|'both'='ip',byteLimit=0){
  return (req:Request,res:Response,next:NextFunction)=>{
    const ip=hash(req.ip||'unknown');
    const acct=req.headers.authorization?hash(req.headers.authorization):ip;
    const bytes=byteLimit?Number(req.headers['content-length']||0):0;
    const keys=keyBy==='ip'?[`ip:${ip}`]:keyBy==='account'?[`acct:${acct}`]:[`ip:${ip}`,`acct:${acct}`];
    for(const k of keys){
      const retry=check(`${name}:${k}`,limit,windowMs,bytes,byteLimit);
      if(retry){
        abuseLog(req.path,req,name);
        res.setHeader('Retry-After',String(retry));
        res.status(429).json({error:'RATE_LIMITED',message:'Trop de demandes, réessaie dans quelques minutes.',messageAr:'برشا محاولات، استنى شوية وعاود.'});
        return;
      }
    }
    next();
  };
}
const H=3600_000,D=24*H,M=60_000;
export function phaseALimits(req:Request,res:Response,next:NextFunction){
  const p=(req.baseUrl||"")+req.path,m=req.method;
  const run=(...mws:ReturnType<typeof rateLimit>[])=>{
    let i=0; const step=(err?:unknown)=>{ if(err||res.headersSent) return; const mw=mws[i++]; if(!mw) return next(); mw(req,res,step); }; step();
  };
  if(m==='POST'&&p==='/api/auth/register') return run(rateLimit('register',5,H));
  if(p==='/api/auth/reference'||p.startsWith('/api/me')) return run(rateLimit('auth-adjacent',60,15*M));
  if(m==='POST'&&(p.startsWith('/api/ai/')||p==='/api/chatbot/ask'))
    return run(rateLimit('ai-min',10,M,'both'),rateLimit('ai-day',40,D,'both'));
  if(m==='POST'&&(/^\/api\/cours(\/[^/]+\/replace)?$/.test(p)))
    return run(rateLimit('upload-cours',20,H,'account'),rateLimit('upload-cours-day',30,D,'account',200*1024*1024));
  if(m==='POST'&&/^\/api\/clubs\/[^/]+\/(image|publications)$/.test(p))
    return run(rateLimit('upload-club',20,H,'account'),
      ...(p.endsWith('/publications')?[rateLimit('publications',10,D,'account')]:[]));
  if(m==='POST'&&p.startsWith('/api/support/')) return run(rateLimit('support',10,H,'account'));
  if(m==='POST'&&p==='/api/announcements') return run(rateLimit('announcements',20,D,'account'));
  if(m==='GET') return run(rateLimit('read',600,15*M));
  return run(rateLimit('write',120,15*M,'both'));
}
export function _resetRateLimits(){buckets.clear();}
