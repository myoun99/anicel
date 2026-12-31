// The mutants of a lane, for a machine with node and flutter: from the checkout's root,
//   node mutants.mjs            every one
//   node mutants.mjs name…      those
// Each is put into lib, the tests below are run, and the file is written back as it was.
import fs from 'node:fs';
import {spawnSync} from 'node:child_process';
const tests=[
 "test/native/a_sheets_ink_is_seen_beneath_the_window_test.dart"
];
const gpu=[];
const muts=[
 [
  "nochange",
  "lib/src/ui/playback/frame_picture_view.dart",
  "    if (_still != null) {\n      _letGoOfTheStill();\n      markNeedsPaint();\n    }",
  "    if (_still == null) {\n      markNeedsPaint();\n    }"
 ],
 [
  "noretry",
  "lib/src/ui/playback/frame_picture_view.dart",
  "if (attached && paper._changes != changes) {",
  "if (!attached && paper._changes != changes) {"
 ],
 [
  "staysthere",
  "lib/src/ui/playback/frame_picture_view.dart",
  "    _under = now;\n    had?._leavesThePlace();",
  "    _under = now;"
 ],
 [
  "notold",
  "lib/src/ui/playback/frame_picture_view.dart",
  "    had?._leavesThePlace();\n    now._comesToTheApp();",
  "    had?._leavesThePlace();"
 ],
 [
  "canvasfirst",
  "lib/src/ui/playback/frame_picture_view.dart",
  "        if (box._paper != null) {\n          break;\n        }",
  "        if (box._paper == null) {\n          break;\n        }"
 ],
 [
  "moved",
  "lib/src/ui/playback/frame_picture_view.dart",
  " has the paper itself painted anew, which tells it.\n      _letGoOfTheStill();",
  " has the paper itself painted anew, which tells it."
 ],
 [
  "otherpixels",
  "lib/src/ui/playback/frame_picture_view.dart",
  "_isPaperForOtherPixels ? null : up",
  "up"
 ],
 [
  "corner",
  "lib/src/ui/playback/paper_under_ink.dart",
  "      corner: (left - overLeft, top - overTop),",
  "      corner: (0, 0),"
 ],
 [
  "tells",
  "lib/src/ui/playback/paper_under_ink.dart",
  "    if (_tells) {\n      _changed();",
  "    if (!_tells) {\n      _changed();"
 ],
 [
  "pasteboard",
  "lib/src/ui/sheet/sheet_ink_layer.dart",
  "            upper.isUnderToo && upper.rect",
  "            !upper.isUnderToo && upper.rect"
 ],
 [
  "drawnon",
  "lib/src/ui/sheet/sheet_ink_layer.dart",
  "      widget.drawnOn &&\n",
  "      !widget.drawnOn &&\n"
 ],
 [
  "photosout",
  "lib/src/ui/sheet/sheet_ink_layer.dart",
  "children: [?widget.paper, ...photos],",
  "children: [...photos],"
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
