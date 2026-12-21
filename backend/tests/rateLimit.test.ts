import { describe, expect, it, vi } from 'vitest';
import { rateLimit, _resetRateLimits } from '../src/middleware/rateLimit.js';
import { isBotRegister, isDisposableEmail, isStrongPassword } from '../src/services/registerGuard.js';

function mockRes(){ const r:any={headersSent:false,setHeader:vi.fn(),status:vi.fn(()=>r),json:vi.fn(()=>r)}; return r; }
describe('Phase A anti-spam',()=>{
  it('429 with Retry-After after limit, normal flow passes',()=>{
    _resetRateLimits(); const mw=rateLimit('register',5,3600000);
    const req:any={ip:'1.2.3.4',path:'/api/auth/register',headers:{}};
    for(let i=0;i<5;i++){const res=mockRes();const next=vi.fn();mw(req,res,next);expect(next).toHaveBeenCalled();}
    const res=mockRes();const next=vi.fn();mw(req,res,next);
    expect(next).not.toHaveBeenCalled();expect(res.status).toHaveBeenCalledWith(429);
    expect(res.setHeader).toHaveBeenCalledWith('Retry-After',expect.any(String));
  });
  it('honeypot and too-fast rejected, human passes',()=>{
    expect(isBotRegister('http://spam',60000)).toBe(true);
    expect(isBotRegister('',500)).toBe(true);
    expect(isBotRegister('',30000)).toBe(false);
    expect(isBotRegister(undefined,undefined)).toBe(false);
  });
  it('disposable email and weak passwords rejected',()=>{
    expect(isDisposableEmail('x@mailinator.com')).toBe(true);
    expect(isDisposableEmail('x@gmail.com')).toBe(false);
    expect(isStrongPassword('12345678')).toBe(false);
    expect(isStrongPassword('password1')).toBe(false);
    expect(isStrongPassword('Soleil2026')).toBe(true);
  });
});
