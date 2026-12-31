import http from 'node:http'; import fs from 'node:fs'; import path from 'node:path'
const R='/Users/amerelsayed/Projects/Xorder-mono/docs/testing/reports/2026-12-29-xorder-tasks'
http.createServer((q,s)=>{const u=new URL(q.url,'http://x');s.setHeader('Access-Control-Allow-Origin','*');s.setHeader('Access-Control-Allow-Headers','content-type');s.setHeader('Access-Control-Allow-Private-Network','true');s.setHeader('Cache-Control','no-store')
if(q.method==='OPTIONS')return s.end()
if(q.method==='POST'){const n=path.basename(u.pathname).replace(/[^\w.-]/g,'_');let b='';q.on('data',d=>b.length<4e6&&(b+=d));q.on('end',()=>{try{const j=JSON.parse(b);fs.mkdirSync(R+'/evidence/'+(process.argv[2]||'after')+'/checks',{recursive:true});fs.writeFileSync(R+'/evidence/'+(process.argv[2]||'after')+'/checks/'+n+'.json',JSON.stringify(j,null,1));s.end('ok')}catch(e){s.statusCode=400;s.end('bad')}});return}
// Signs a QA test user in without the password ever reaching the page or a log. Needs QA_PASSWORD in the environment.
if(u.pathname==='/token'){const n=u.searchParams.get('u')||'',o=q.headers.origin||'';if(!/^(qa-[a-z]+|admin)$/.test(n)||!/^http:\/\/[a-z-]+\.localhost:5280$/.test(o)){s.statusCode=403;return s.end()}
fetch('http://127.0.0.1:8210/api/auth/login',{method:'POST',headers:{'content-type':'application/json',accept:'application/json'},body:JSON.stringify({username:n,password:process.env.QA_PASSWORD,...(n==='admin'?{}:{restaurant:/qa-(empty|expired)/.test(n)?n:'mahsoub-restaurnt'})})}).then(r=>r.json()).then(j=>s.end(j.token||''));return}
const f={'/run.js':['tools/qa-run.js','text/javascript'],'/final.js':['tools/qa-final.js','text/javascript'],'/check.js':['tools/layout-check.js','text/javascript'],'/selftest':['tools/layout-check-selftest.html','text/html']}[u.pathname];if(!f){s.statusCode=404;return s.end()}
s.setHeader('Content-Type',f[1]+'; charset=utf-8');s.end(fs.readFileSync(path.resolve(R,f[0])))}).listen(8399,'127.0.0.1',()=>console.log('up'))
