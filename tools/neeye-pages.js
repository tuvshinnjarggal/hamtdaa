/* Makes neeye/<question id>/index.html and neeye/og/<question id>.jpg, so that a shared «Нэгнээ нээе» link shows its question
   in Messenger, Instagram and other previews. Run it after changing NY_Q in index.html:  node tools/neeye-pages.js
   The page only knows which public question it is. Names, answers and the room key (after #) are never in it. */
const fs=require("fs"), path=require("path"), http=require("http"), {chromium}=require("playwright");
const root=path.join(__dirname,".."), src=fs.readFileSync(path.join(root,"index.html"),"utf8");
const from=src.indexOf("const NY_Q = ["), NY_Q=new Function(src.slice(from,src.indexOf("\n];",from)+3)+"return NY_Q;")();
const css=/night\.css\?v=(\d+)/.exec(src)[1];
const C={op:"#cdb4ff",tt:"#ff9ad3",gs:"#8fe3c8",if:"#ffb38f",tg:"#a9d6ff",ch:"#ff9488",em:"#ffe08a"};
const esc=s=>s.replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;").replace(/"/g,"&quot;");
const list=NY_Q[0].map((q,i)=>({id:100+i,q})).filter(x=>x.q[4]);
const page=({id,q})=>`<!doctype html>
<html lang="mn">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<script>
var k=location.hash.slice(1);
if(/^[a-z2-9]{22}(\\.[0-9a-f]{20})?$/.test(k)) location.replace("../../#/neeye/"+k);
</script>
<title>${esc(q[1])} | Нэгнээ нээе</title>
<meta name="description" content="Хоёулаа хариулбал хоёр хариулт зэрэг нээгдэнэ.">
<meta name="robots" content="noindex">
<meta name="theme-color" content="#0a0a0d">
<meta property="og:type" content="website">
<meta property="og:site_name" content="Хамтдаа">
<meta property="og:locale" content="mn_MN">
<meta property="og:url" content="https://hamtdaa.app/neeye/${id}/">
<meta property="og:title" content="${esc(q[1])}">
<meta property="og:description" content="Чи юу гэж хариулах вэ? Хоёулаа хариулбал зэрэг нээгдэнэ.">
<meta property="og:image" content="https://hamtdaa.app/neeye/og/${id}.jpg">
<meta property="og:image:width" content="1200">
<meta property="og:image:height" content="630">
<meta property="og:image:alt" content="${esc(q[1])}">
<meta name="twitter:card" content="summary_large_image">
<link rel="icon" type="image/png" sizes="192x192" href="../../icon-192.png">
<link rel="stylesheet" href="../../assets/night.css?v=${css}">
<style>body{margin:0;background:#0a0a0d;color:#fafafd;font-family:Montserrat,system-ui,sans-serif}main{box-sizing:border-box;max-width:520px;min-height:100dvh;margin:auto;padding:26px 20px;display:flex;flex-direction:column;justify-content:center;gap:18px}h1{margin:0;background:${C[q[0]]};color:#260b28;border-radius:26px;padding:24px 20px;font-size:27px;line-height:1.22;letter-spacing:-.03em;font-weight:800}p{margin:0;color:#c2bfcb;line-height:1.55}a{display:block;text-align:center;background:var(--flair);color:#fff;font-weight:750;font-size:18px;padding:17px;border-radius:15px;text-decoration:none}</style>
</head>
<body><main><h1>${esc(q[1])}</h1><p>Чи юу гэж хариулах вэ? Нэгнээ нээе дээр хоёулаа хариулбал хоёр хариулт зэрэг нээгдэж, яриа тэндээс үргэлжилнэ.</p><a href="../../#/neeye">Өөрөө үзэх</a></main></body>
</html>
`;
const art=({q})=>{ const n=q[1].length, s=n<45?76:n<65?66:58; return `<!doctype html><meta charset=utf-8><base href="http://127.0.0.1:8799/"><link rel=stylesheet href="assets/night.css"><style>
body{margin:0;width:1200px;height:630px;box-sizing:border-box;background:#170e1a;font-family:Montserrat;color:#260b28;padding:40px}
.k{height:550px;box-sizing:border-box;border-radius:56px;background:${C[q[0]]};padding:48px 54px;display:flex;flex-direction:column}
.l{display:flex;align-items:center;gap:12px;font-weight:800;font-size:34px;letter-spacing:-.05em}.l img{width:42px;filter:brightness(0) opacity(.86)}
h1{margin:auto 0;font-size:${s}px;line-height:1.13;letter-spacing:-.04em;font-weight:800;text-wrap:balance}
.r{display:grid;grid-template-columns:1fr 1fr;gap:20px}.r div{border-radius:30px;padding:25px 30px;font-size:31px;font-weight:700;letter-spacing:-.02em;background:#ffffffa6;display:flex;gap:16px;align-items:center}
.r .s{background:repeating-linear-gradient(135deg,#260b28 0 18px,#35163a 18px 36px);color:#fff}svg{width:36px;height:36px;fill:none;stroke:currentColor;stroke-width:2.2;stroke-linecap:round;stroke-linejoin:round}</style>
<div class=k><div class=l><img src="assets/mark.svg">hamtdaa</div><h1>${esc(q[1])}</h1><div class=r><div class=s><svg viewBox="0 0 24 24"><rect x="5" y="11" width="14" height="9" rx="2.5"/><path d="M8 11V8a4 4 0 0 1 8 0v3"/></svg>Би хариулчихсан</div><div>Чи юу гэх вэ?</div></div></div>`; };
(async()=>{
  const out=path.join(root,"neeye"); fs.mkdirSync(path.join(out,"og"),{recursive:true});
  const keep=new Set(list.map(x=>String(x.id)));   // pages of retired questions stay: old links must still open
  const srv=http.createServer((q,r)=>{ const f=path.join(root,decodeURIComponent(q.url.split("?")[0])); if(!f.startsWith(root)||!fs.existsSync(f)||fs.statSync(f).isDirectory()){ r.writeHead(404); r.end(); return; } r.writeHead(200,{"content-type":{".css":"text/css",".svg":"image/svg+xml",".woff2":"font/woff2"}[path.extname(f)]||"text/plain","access-control-allow-origin":"*"}); fs.createReadStream(f).pipe(r); }).listen(8799);
  const br=await chromium.launch(), work=[...list];
  await Promise.all([1,2,3,4].map(async()=>{ const p=await br.newPage({viewport:{width:1200,height:630}}); for(let x;x=work.shift();){ fs.mkdirSync(path.join(out,String(x.id)),{recursive:true}); fs.writeFileSync(path.join(out,String(x.id),"index.html"),page(x));
    await p.setContent(art(x),{waitUntil:"load"}); await p.evaluate(()=>Promise.all([600,700,800].map(w=>document.fonts.load(w+" 20px Montserrat","Үүөhamtdaa")))); const over=await p.evaluate(()=>{ const k=document.querySelector(".k"); return k.scrollHeight>k.clientHeight||!document.fonts.check("800 20px Montserrat","Ү"); }); if(over) console.log("check",x.id,x.q[1]);
    await p.screenshot({path:path.join(out,"og",x.id+".jpg"),type:"jpeg",quality:82}); } }));
  await br.close(); srv.close(); console.log(keep.size,"pages");
})();
