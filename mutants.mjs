// The mutants of a lane, for a machine with node and flutter: from the checkout's root,
//   node mutants.mjs            every one
//   node mutants.mjs name…      those
// Each is put into lib, the tests below are run, and the file is written back as it was.
import fs from 'node:fs';
import {spawnSync} from 'node:child_process';
const tests=[
 "test/ui/canvas/a_frame_that_waits_for_its_plugins_holds_its_picture_test.dart",
 "test/ui/canvas/a_stroke_through_a_frames_steps_is_all_there_test.dart",
 "test/ui/session/a_value_let_go_of_gives_up_what_ran_before_it_test.dart",
 "test/ui/playback/engine_frame_picture_store_test.dart"
];
const gpu=["test/ui/canvas/a_stroke_through_a_frames_steps_is_all_there_test.dart"];
const muts=[
 [
  "neverstays",
  "lib/src/ui/playback/frame_picture_view.dart",
  "            _store.holds(handed) && !_inkIsInHand\n        ? null\n        : of;",
  "            _store.holds(handed) && !_inkIsInHand\n        ? null\n        : null;"
 ],
 [
  "inkgives",
  "lib/src/ui/playback/frame_picture_view.dart",
  "            _store.holds(handed) && !_inkIsInHand\n",
  "            _store.holds(handed)\n"
 ],
 [
  "gaveup",
  "lib/src/ui/playback/frame_picture_view.dart",
  "    return _pictures.gaveUpAt(handed) ||\n            _store",
  "    return _store"
 ],
 [
  "anycel",
  "lib/src/ui/playback/frame_picture_view.dart",
  " ||\n        _celDrawnOnOf(of) != _celDrawnOnOf(widget.nodes)) {",
  ") {"
 ],
 [
  "nosteps",
  "lib/src/ui/playback/frame_picture_view.dart",
  "        !waitsForItsSteps(widget.nodes) ||\n        _celDrawnOnOf",
  "        _celDrawnOnOf"
 ],
 [
  "nolookafter",
  "lib/src/ui/playback/frame_picture_view.dart",
  "    if (_standsOn != null && !_inkIsInHand) {\n      _looksAfterTheFrame();\n    }\n",
  ""
 ],
 [
  "nopass",
  "lib/src/ui/playback/frame_picture_view.dart",
  "              _passedOver(key, nodes, picture);\n",
  ""
 ],
 [
  "passink",
  "lib/src/ui/playback/frame_picture_view.dart",
  "        _standsOn == null ||\n        _inkIsInHand ||\n",
  "        _standsOn == null ||\n"
 ],
 [
  "passold",
  "lib/src/ui/playback/frame_picture_view.dart",
  "        picture.frameIndex != widget.picture.frameIndex ||\n        _pictures.keyOfStack(nodes, widget.picture) != key) {",
  "        picture.frameIndex != widget.picture.frameIndex) {"
 ],
 [
  "passframe",
  "lib/src/ui/playback/frame_picture_view.dart",
  "        picture.frameIndex != widget.picture.frameIndex ||\n        _pictures",
  "        _pictures"
 ],
 [
  "notsaid",
  "lib/src/ui/playback/frame_picture_view.dart",
  "        _writtenAsAnother || _standsOn == null && _looked?.key != _showing;",
  "        _writtenAsAnother;"
 ],
 [
  "alwayssaid",
  "lib/src/ui/playback/frame_picture_view.dart",
  "_writtenAsAnother || _standsOn == null && _looked?.key",
  "_writtenAsAnother || _looked?.key"
 ],
 [
  "nottaken",
  "lib/src/ui/playback/frame_picture_view.dart",
  "    _writtenAsAnother = false;\n    there.tellAs",
  "    there.tellAs"
 ],
 [
  "pageon",
  "lib/src/ui/playback/frame_picture_view.dart",
  "    if (key == _showing && !_writtenAsAnother) {",
  "    if (key == _showing) {"
 ],
 [
  "keptso",
  "lib/src/ui/playback/frame_picture_view.dart",
  "  ) => _showsUnstored(tokens) || _writtenAsAnother\n",
  "  ) => _showsUnstored(tokens)\n"
 ],
 [
  "notatall",
  "lib/src/ui/playback/engine_frame_picture_store.dart",
  "      lay.givenUp.giveUp();\n",
  "      lay.givenUp;\n"
 ],
 [
  "wantedtoo",
  "lib/src/ui/playback/engine_frame_picture_store.dart",
  "      if (lay.unwanted) {\n        lay.givenUp",
  "      {\n        lay.givenUp"
 ],
 [
  "joinsended",
  "lib/src/ui/playback/engine_frame_picture_store.dart",
  "queued.key == key && !queued.givenUp.isSo",
  "queued.key == key"
 ],
 [
  "neveranswers",
  "lib/src/ui/playback/engine_frame_picture_store.dart",
  "      if (!lay.done.isCompleted) {\n        lay.done.complete(null);\n      }\n",
  ""
 ],
 [
  "firstalone",
  "lib/src/ui/playback/engine_frame_picture_store.dart",
  "    for (final lay in _lays) {\n      if (lay.unwanted)",
  "    for (final lay in _lays.skip(1)) {\n      if (lay.unwanted)"
 ],
 [
  "failedstep",
  "lib/src/ui/canvas/fx_plugin_stages.dart",
  "if (done == null && (givenUp?.isSo ?? false))",
  "if (done == null && false)"
 ],
 [
  "notheard",
  "lib/src/ui/canvas/fx_plugin_stages.dart",
  "    _input?.givenUp = givenUp;\n",
  ""
 ],
 [
  "inhandtoo",
  "lib/src/ui/playback/frame_pictures.dart",
  "if (!(framesInFlight?.call() ?? false))",
  "if (true)"
 ],
 [
  "notasked",
  "lib/src/ui/playback/frame_pictures.dart",
  "    giveUpWhatNobodyWaitsFor();\n    return _make(",
  "    return _make("
 ],
 [
  "novalue",
  "lib/src/ui/editor_session_manager.dart",
  "for (final inHand in [dragPreview, opacityVerbs.dragPreview])",
  "for (final inHand in [opacityVerbs.dragPreview])"
 ],
 [
  "noslider",
  "lib/src/ui/editor_session_manager.dart",
  "for (final inHand in [dragPreview, opacityVerbs.dragPreview])",
  "for (final inHand in [dragPreview])"
 ],
 [
  "nohand",
  "lib/src/ui/session/playback_rig.dart",
  "    framesInFlight: _framesInFlight,\n",
  ""
 ]
];
const only=process.argv.slice(2);
const status=()=>spawnSync('git',['status','--short','--','lib','test'],{encoding:'utf8'}).stdout.trim();
if(status()){console.log('lib or test is not clean:\n'+status());process.exit(1)}
const read=f=>fs.readFileSync(f,'utf8');
for(const [n,f,a] of muts){const c=read(f).replace(/\r\n/g,'\n').split(a).length-1;if(c!==1){console.log('ANCHOR',n,'stands',c,'times');process.exit(1)}}
const runs=[[tests.filter(t=>!gpu.includes(t)),[]],[gpu,['--enable-impeller','--enable-flutter-gpu']]].filter(([t])=>t.length);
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
