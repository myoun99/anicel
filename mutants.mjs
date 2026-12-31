// The mutants of a lane, for a machine with node and flutter: from the checkout's root,
//   node mutants.mjs            every one
//   node mutants.mjs name…      those
// Each is put into lib, the tests below are run, and the file is written back as it was.
import fs from 'node:fs';
import {spawnSync} from 'node:child_process';
const tests=[
 "test/ui/canvas/the_flip_window_is_a_cross_until_it_takes_its_way_test.dart",
 "test/ui/canvas/a_finger_held_is_its_gesture_test.dart",
 "test/ui/canvas/canvas_touch_control_engine_test.dart",
 "test/ui/canvas/flip_hud_controller_test.dart",
 "test/ui/shortcuts/touch_shortcuts_test.dart",
 "test/ui/input/input_settings_dialog_test.dart",
 "test/models/app_input_settings_test.dart"
];
const gpu=[];
const muts=[
 [
  "norest",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "      _waitForRest();\n",
  ""
 ],
 [
  "norestart",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "  void _waitForRest() {\n    _resting?.cancel();\n",
  "  void _waitForRest() {\n    if (_resting?.isActive ?? false) return;\n"
 ],
 [
  "offnow",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "    if (seconds <= 0) {\n      return;\n    }\n    _resting",
  "    _resting"
 ],
 [
  "palm",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "    if (_handsDown.isNotEmpty || widget.touchLocked()) {\n      return;\n    }\n    final action = _actionHere();",
  "    final action = _actionHere();"
 ],
 [
  "palmlocked",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "_handsDown.isNotEmpty || widget.touchLocked()",
  "_handsDown.isNotEmpty"
 ],
 [
  "pencancel",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "and it decides no more.\n    _resting?.cancel();\n",
  "and it decides no more.\n"
 ],
 [
  "penends",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "    if (_groupDecided && !_groupBegun) {\n      _endGroup();\n    }\n",
  ""
 ],
 [
  "penendsall",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "if (_groupDecided && !_groupBegun) {",
  "if (_groupPointers.isNotEmpty) {"
 ],
 [
  "told",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "          action: action,\n          over:",
  "          action: CanvasTouchDragAction.none,\n          over:"
 ],
 [
  "toldbegun",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "    _groupBegun = true;\n    _told.value = null;\n",
  "    _groupBegun = true;\n"
 ],
 [
  "toldend",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "    _groupBegun = false;\n    _told.value = null;\n",
  "    _groupBegun = false;\n"
 ],
 [
  "toldhigh",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  ".reduce(math.min)",
  ".reduce(math.max)"
 ],
 [
  "fades",
  "lib/src/ui/canvas/flip_hud_controller.dart",
  "if (!_visible || wentNoWay) {",
  "if (!_visible) {"
 ],
 [
  "goneall",
  "lib/src/ui/canvas/flip_hud_controller.dart",
  "if (!_visible || wentNoWay) {",
  "if (true) {"
 ],
 [
  "twice",
  "lib/src/ui/canvas/flip_hud_overlay.dart",
  "        canvas.clipRect(\n          Rect.fromLTRB(0, frames.top, size.width, frames.bottom),\n          clipOp: ui.ClipOp.difference,\n        );\n",
  ""
 ],
 [
  "norows",
  "lib/src/ui/canvas/flip_hud_overlay.dart",
  "    if (axis != FlipHudAxis.frame) {\n      canvas.save();",
  "    if (axis == FlipHudAxis.row) {\n      canvas.save();"
 ],
 [
  "noframes",
  "lib/src/ui/canvas/flip_hud_overlay.dart",
  "    if (axis != FlipHudAxis.row) {\n",
  "    if (axis == FlipHudAxis.frame) {\n"
 ],
 [
  "onearrow",
  "lib/src/ui/canvas/flip_hud_overlay.dart",
  "for (final end in [Alignment.topCenter, Alignment.bottomCenter])",
  "for (final end in [Alignment.topCenter])"
 ],
 [
  "arrowin",
  "lib/src/ui/canvas/flip_hud_overlay.dart",
  "rows.inflate(arrow / 2)",
  "rows.deflate(arrow / 2)"
 ],
 [
  "above",
  "lib/src/ui/canvas/flip_hud_overlay.dart",
  "final bottom = clear ? middle.dy + rowExtent / 2 : box.height;",
  "final bottom = middle.dy + rowExtent / 2;"
 ],
 [
  "wall",
  "lib/src/ui/canvas/flip_hud_overlay.dart",
  "anchor.dx > bounds.width / 2",
  "anchor.dx < bounds.width / 2"
 ],
 [
  "middle",
  "lib/src/ui/canvas/flip_hud_overlay.dart",
  "standing ? Offset(size.height - middle.dy, middle.dx) : middle",
  "middle"
 ],
 [
  "slidekey",
  "lib/src/ui/canvas/flip_hud_overlay.dart",
  "'flip-hud-$frameStep-$standing'",
  "'flip-hud-${axis.name}-$frameStep-$standing'"
 ],
 [
  "icons",
  "lib/src/ui/canvas/decided_gesture_mark.dart",
  "CanvasTouchDragAction.brushSize => Icons.line_weight",
  "CanvasTouchDragAction.brushSize => Icons.pinch_outlined"
 ],
 [
  "iconinside",
  "lib/src/ui/canvas/decided_gesture_mark.dart",
  "at.clamp(inset, room < inset ? inset : room)",
  "at"
 ],
 [
  "iconlift",
  "lib/src/ui/canvas/decided_gesture_mark.dart",
  "hand.dy - FlipHudMetrics.lift - childSize.height",
  "hand.dy - childSize.height"
 ],
 [
  "drawtoo",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "      case CanvasTouchDragAction.draw:\n      case CanvasTouchDragAction.none:\n        return;\n      case CanvasTouchDragAction.flip:\n        _decideGroup(action);",
  "      case CanvasTouchDragAction.draw:\n        _decideGroup(action);\n      case CanvasTouchDragAction.none:\n        return;\n      case CanvasTouchDragAction.flip:\n        _decideGroup(action);"
 ],
 [
  "nonetoo",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "      case CanvasTouchDragAction.none:\n        return;\n      case CanvasTouchDragAction.flip:\n        _decideGroup(action);",
  "        return;\n      case CanvasTouchDragAction.none:\n        _decideGroup(action);\n      case CanvasTouchDragAction.flip:\n        _decideGroup(action);"
 ],
 [
  "nowindow",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "        _showFlip(FlipHudAxis.either);\n",
  ""
 ],
 [
  "navnot",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "      case CanvasTouchDragAction.navigate:\n      case CanvasTouchDragAction.brushSize:\n        _decideGroup(action);\n",
  "      case CanvasTouchDragAction.navigate:\n      case CanvasTouchDragAction.brushSize:\n        return;\n"
 ],
 [
  "nocancelatdecide",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "  void _decideGroup(CanvasTouchDragAction action) {\n    _resting?.cancel();\n",
  "  void _decideGroup(CanvasTouchDragAction action) {\n"
 ],
 [
  "nonote",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "    CanvasTouchContacts.noteDecided(this);\n",
  ""
 ],
 [
  "census",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "    return CanvasTouchContacts.appWideCount > _groupPointers.length\n",
  "    return CanvasTouchContacts.appWideCount < 0\n"
 ],
 [
  "noclaim",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "    for (final pointer in _groupPointers) {\n      _holdForTheGesture(pointer);\n    }\n    switch",
  "    switch"
 ],
 [
  "claimsatrest",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "    _groupDecided = true;\n",
  "    _groupDecided = true;\n    _groupPointers.forEach(_holdForTheGesture);\n"
 ],
 [
  "begunatrest",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "    _groupDecided = true;\n",
  "    _groupDecided = true;\n    _groupBegun = true;\n"
 ],
 [
  "nowturn",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "        _showFlip(\n          _flipsFrames(horizontal) ? FlipHudAxis.frame : FlipHudAxis.row,\n        );\n",
  ""
 ],
 [
  "staleanchor",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "        _navStartFocal = null;\n      case CanvasTouchDragAction.brushSize:\n      //",
  "      case CanvasTouchDragAction.brushSize:\n      //"
 ],
 [
  "framestep",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "(horizontal == null || _flipsFrames(horizontal))",
  "(horizontal != null && _flipsFrames(horizontal))"
 ],
 [
  "framesteprows",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "(horizontal == null || _flipsFrames(horizontal))",
  "true"
 ],
 [
  "resetcancel",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "    _groupDownPositions.clear();\n    _resting?.cancel();\n",
  "    _groupDownPositions.clear();\n"
 ],
 [
  "resetnote",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "    _resting?.cancel();\n    CanvasTouchContacts.noteEnded(this);\n    _groupDecided",
  "    _resting?.cancel();\n    _groupDecided"
 ],
 [
  "disposenote",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "    _resting?.cancel();\n    CanvasTouchContacts.noteEnded(this);\n    // Nor",
  "    _resting?.cancel();\n    // Nor"
 ],
 [
  "disposecancel",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "    _resting?.cancel();\n    CanvasTouchContacts.noteEnded(this);\n    // Nor",
  "    CanvasTouchContacts.noteEnded(this);\n    // Nor"
 ],
 [
  "resetdecided",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "    _groupDecided = false;\n",
  ""
 ],
 [
  "resetbegun",
  "lib/src/ui/canvas/canvas_viewport_gesture_layer.dart",
  "    _groupBegun = false;\n    _told",
  "    _told"
 ],
 [
  "shortcut",
  "lib/src/ui/shortcuts/touch_shortcuts.dart",
  "    if (CanvasTouchContacts.aGestureIsDecided) {\n      return;\n    }\n",
  ""
 ],
 [
  "offword",
  "lib/src/ui/dialogs/input_settings_dialog.dart",
  "seconds == 0 ? strings.commonOff : derived",
  "derived"
 ],
 [
  "steps",
  "lib/src/ui/dialogs/input_settings_dialog.dart",
  "              divisions: 15,\n",
  "              divisions: 10,\n"
 ],
 [
  "jsonout",
  "lib/src/models/app_input_settings.dart",
  "    'fingersDecideAfter': fingersDecideAfter,\n",
  ""
 ],
 [
  "equal",
  "lib/src/models/app_input_settings.dart",
  "      other.fingersDecideAfter == fingersDecideAfter &&\n",
  ""
 ],
 [
  "default",
  "lib/src/models/app_input_settings.dart",
  "    this.fingersDecideAfter = 0.4,",
  "    this.fingersDecideAfter = 0.6,"
 ],
 [
  "defaultread",
  "lib/src/models/app_input_settings.dart",
  "?? 0.4,",
  "?? 0.6,"
 ],
 [
  "help",
  "lib/src/ui/widgets/settings_rows.dart",
  "    help: help,\n    enabled: onChanged != null,\n    control: SizedBox(",
  "    enabled: onChanged != null,\n    control: SizedBox("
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
