const DISPOSABLE=new Set(['mailinator.com','tempmail.com','temp-mail.org','guerrillamail.com','10minutemail.com','yopmail.com','throwaway.email','getnada.com','sharklasers.com','maildrop.cc','dispostable.com','fakeinbox.com','trashmail.com','mintemail.com','mohmal.com','emailondeck.com']);
const WEAK=new Set(['12345678','123456789','password','password1','azerty123','qwerty123','1234567890','moncampus','tunisie123','iloveyou','admin123']);
export const isDisposableEmail=(email:string)=>DISPOSABLE.has(email.split('@')[1]?.toLowerCase()??'');
export const isStrongPassword=(pw:string)=>pw.length>=8&&/[A-Za-z]/.test(pw)&&/\d/.test(pw)&&!WEAK.has(pw.toLowerCase());
export const isBotRegister=(website?:string,formElapsedMs?:number)=>
  Boolean(website&&website.trim())||(formElapsedMs!==undefined&&formElapsedMs<3000);
