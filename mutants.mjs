// The mutants of a lane, for a machine with node and flutter: from the checkout's root,
//   node mutants.mjs            every one
//   node mutants.mjs name…      those
// Each is put into lib, the tests below are run, and the file is written back as it was.
import fs from 'node:fs';
import {spawnSync} from 'node:child_process';
const tests=[
 "test/native/a_canvas_beneath_the_window_looks_as_in_the_app_test.dart",
 "test/native/a_stack_of_screens_is_held_and_moved_as_one_frame_is_test.dart",
 "test/ui/camera/the_dim_lies_in_the_editing_canvass_picture_alone_test.dart",
 "test/native/a_step_is_seen_beneath_the_window_test.dart",
 "test/native/a_screen_draws_on_no_surface_flutter_may_still_read_test.dart"
];
const gpu=[];
const muts=[
 [
  "neverlaid",
  "lib/src/ui/playback/frame_picture_view.dart",
  "      if (beneath) ...?_overBeneath?.parts,\n",
  ""
 ],
 [
  "alwayslaid",
  "lib/src/ui/playback/frame_picture_view.dart",
  "      if (beneath) ...?_overBeneath?.parts,",
  "      ...?_overBeneath?.parts,"
 ],
 [
  "noredraw",
  "lib/src/ui/playback/frame_picture_view.dart",
  "        (another &&\n            (_shownThrough",
  "        (false &&\n            (_shownThrough"
 ],
 [
  "redrawalways",
  "lib/src/ui/playback/frame_picture_view.dart",
  "            (_shownThrough.texture?.wasLastDrawnToBeBeneath ?? false)) ||",
  "            true) ||"
 ],
 [
  "notanew",
  "lib/src/ui/playback/frame_picture_view.dart",
  "} else if (moved || placed || another) {",
  "} else if (moved || placed) {"
 ],
 [
  "nottold",
  "lib/src/ui/playback/frame_picture_view.dart",
  "      heldBeneath,\n    );\n    if (up",
  "      null,\n    );\n    if (up"
 ],
 [
  "heldalways",
  "lib/src/ui/playback/frame_picture_view.dart",
  "      _seen.now?.isDrawnToBeBeneath ?? false ? _shownFor()?.overBeneath : null;",
  "      _shownFor()?.overBeneath;"
 ],
 [
  "saysnothing",
  "lib/src/ui/playback/frame_picture_view.dart",
  "    overBeneath: _overBeneath?.says,\n  );",
  "    overBeneath: null,\n  );"
 ],
 [
  "posenow",
  "lib/src/ui/editor_canvas_area.dart",
  "held?.pose ?? session.camera",
  "session.camera"
 ],
 [
  "sizenow",
  "lib/src/ui/editor_canvas_area.dart",
  "build(pose, held?.size ?? _cameraFrameSizeShown(session))",
  "build(pose, _cameraFrameSizeShown(session))"
 ],
 [
  "apptoo",
  "lib/src/ui/editor_canvas_area.dart",
  "_dimHeld(context) == null ? _dimOpacity : 0",
  "_dimOpacity"
 ],
 [
  "overundimmed",
  "lib/src/ui/canvas_area/interactive_canvas_build.dart",
  "      opacity: held?.opacity ?? 0,",
  "      opacity: 0,"
 ],
 [
  "holegone",
  "lib/src/ui/canvas_area/interactive_canvas_build.dart",
  "if (held != null || editing && _cameraOverlayVisible)",
  "if (editing && _cameraOverlayVisible)"
 ],
 [
  "runtoo",
  "lib/src/ui/canvas_area/interactive_canvas_build.dart",
  "overBeneath: !_isPlaybackActive && _cameraOverlayVisible",
  "overBeneath: _cameraOverlayVisible"
 ],
 [
  "shownonly",
  "lib/src/native/screen_texture.dart",
  "(_frames.laying ?? _frames.shown)?.beneath",
  "_frames.shown?.beneath"
 ],
 [
  "checkercorner",
  "lib/src/ui/canvas/layer_stack/layer_stack_engine_screen.dart",
  "at.shape, light, dark, cell, corner",
  "at.shape, light, dark, cell"
 ],
 [
  "asksforall",
  "lib/src/native/screen_texture.dart",
  "if (_waiting.any((screen) => !screen._waitsForTheCompositorAlone)) {",
  "if (_waiting.isNotEmpty) {"
 ],
 [
  "nolook",
  "lib/src/native/screen_texture.dart",
  "if (_waiting.any((screen) => screen._waitsForTheCompositorAlone)) {",
  "if (_waiting.length > 99) {"
 ],
 [
  "noframe",
  "lib/src/native/screen_texture.dart",
  "if (_waiting.any((screen) => !screen._waitsForTheCompositorAlone)) {",
  "if (_waiting.length > 99) {"
 ],
 [
  "onlyonce",
  "lib/src/native/screen_texture.dart",
  "      _tellThoseThatWait();\n      _looksAgain();\n    }",
  "      _tellThoseThatWait();\n    }"
 ],
 [
  "flutters",
  "lib/src/native/screen_texture.dart",
  "      _on.textures[surface].unread == 0 && !_isReadByFlutter(surface),",
  "      !_isReadByFlutter(surface),"
 ],
 [
  "fluttersgpu",
  "lib/src/native/screen_texture.dart",
  "      _on.textures[surface].unread == 0 && !_isReadByFlutter(surface),",
  "      _on.textures[surface].unread == 0,"
 ],
 [
  "looksongone",
  "lib/src/native/screen_texture.dart",
  "      _look?.cancel();\n      _look = null;\n",
  ""
 ],
 [
  "lackednone",
  "lib/src/native/screen_turns.dart",
  "    _lacked = free == null ? unread : null;",
  "    _lacked = unread;"
 ],
 [
  "looksgone",
  "lib/src/native/screen_texture.dart",
  "    if (SchedulerBinding.instance.framesEnabled) {\n      _tellThoseThatWait();",
  "    if (true) {\n      _tellThoseThatWait();"
 ],
 [
  "saysnomore",
  "lib/src/native/screen_texture.dart",
  "      _tellThoseThatWait();\n      _looksAgain();\n    }\n  }\n\n  static void _tell",
  "      _looksAgain();\n    }\n  }\n\n  static void _tell"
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
