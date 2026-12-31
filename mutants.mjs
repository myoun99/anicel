// The mutants of a lane, for a machine with node and flutter: from the checkout's root,
//   node mutants.mjs            every one
//   node mutants.mjs name…      those
// Each is put into lib, the tests below are run, and the file is written back as it was.
import fs from 'node:fs';
import {spawnSync} from 'node:child_process';
const tests=[
 "test/native/a_step_is_seen_beneath_the_window_test.dart",
 "test/native/a_canvas_beneath_the_window_looks_as_in_the_app_test.dart"
];
const gpu=[];
const muts=[
 [
  "posenow",
  "lib/src/ui/editor_canvas_area.dart",
  "held?.pose ?? session.camera",
  "session.camera"
 ],
 [
  "shownonly",
  "lib/src/native/screen_texture.dart",
  "(_frames.laying ?? _frames.shown)?.beneath",
  "_frames.shown?.beneath"
 ],
 [
  "looksongone",
  "lib/src/native/screen_texture.dart",
  "    if (_waiting.isEmpty) {\n      _look?.cancel();\n      _look = null;\n    }\n",
  ""
 ]
];
const only=process.argv.slice(2);
const status=()=>spawnSync('git',['status','--short','--','lib','test'],{encoding:'utf8'}).stdout.trim();
if(status()){console.log('lib or test is not clean:\n'+status());process.exit(1)}
const read=f=>fs.readFileSync(f,'utf8');
for(const [n,f,a] of muts){const c=read(f).replace(/\r\n/g,'\n').split(a).length-1;if(c!==1){console.log('ANCHOR',n,'stands',c,'times');process.exit(1)}}
const runs=[[tests.filter(t=>!gpu.includes(t)),["--name","^(?!.*by the engine)"]],[gpu,['--enable-impeller','--enable-flutter-gpu']]].filter(([t])=>t.length);
const run=n=>{const all=runs.map(([t,flags])=>spawnSync('flutter',['test','--no-pub','-j','4','-r','expanded',...flags,...t],{encoding:'utf8',maxBuffer:1<<28,timeout:1200000}));
 const log=all.map(r=>(r.stdout||'')+(r.stderr||'')).join('\n'),r={status:all.every(r=>r.status===0)?0:1};
 const red=[...new Set([...log.matchAll(/: (.*) \[E\]/g)].map(m=>m[1].slice(0,80)))];
 const comp=red.length===0&&r.status!==0?' DID NOT COMPILE OR TIMED OUT':'';
 console.log(new Date().toTimeString().slice(0,5),n,r.status===0?'GREEN (lives)':'red'+comp,'|',red.slice(0,3).join(' ; '));return r.status};
if(run('none')!==0){console.log('the tests are red as they are');process.exit(1)}
for(const [n,f,a,b] of muts){if(only.length&&!only.includes(n))continue;const was=read(f);
 const t=was.replace(/\r\n/g,'\n').replace(a,()=>b);fs.writeFileSync(f,was.includes('\r\n')?t.replace(/\n/g,'\r\n'):t);
 try{run(n)}finally{fs.writeFileSync(f,was)}}
console.log('left:',status()||'clean');
