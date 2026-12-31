// The mutants of the curve lane, for a machine with node and flutter: from the checkout's root,
//   node mutants_curve.mjs            every one
//   node mutants_curve.mjs name…      those
// Each is put into lib, the tests below are run, and the file is written back as it was.
import fs from 'node:fs';
import {spawnSync} from 'node:child_process';
const tests=[
 "test/services/stroke_curve_test.dart",
 "test/services/what_is_shown_ahead_moves_nothing_of_the_stroke_test.dart",
 "test/ui/canvas/a_line_shown_to_the_pen_leaves_nothing_behind_test.dart",
 "test/ui/canvas/a_quick_stroke_is_curved_through_its_points_test.dart",
 "test/ui/canvas/a_stabilised_line_ends_where_the_pen_lifted_test.dart",
 "test/ui/canvas/a_line_comes_in_and_goes_out_test.dart",
 "test/ui/canvas/a_stroke_steps_for_the_cels_it_runs_on_into_test.dart",
 "test/ui/sheet/a_stroke_across_opens_what_it_comes_to_test.dart",
 "test/models/app_input_settings_test.dart"
];
const muts=[
 [
  "rests",
  "lib/src/services/stroke_curve.dart",
  "    if (from.position == point.position) {\n      return (stays: const [], ahead: point);\n    }\n",
  ""
 ],
 [
  "noread",
  "lib/src/services/stroke_curve.dart",
  "            (index + 1) / laid.length,",
  "            1,"
 ],
 [
  "finishes",
  "lib/src/services/stroke_curve.dart",
  "_moved ? [_last] : const []",
  "[_last]"
 ],
 [
  "nodice",
  "lib/src/services/brush_stroke_dabs.dart",
  "      for (final dice in _dice) dice.mark(),\n",
  ""
 ],
 [
  "nowalk",
  "lib/src/services/brush_stroke_dabs.dart",
  "      if (last != null) _walk.mark(),\n",
  ""
 ],
 [
  "noinout",
  "lib/src/services/brush_stroke_dabs.dart",
  "      _inAndOut.mark(),\n",
  ""
 ],
 [
  "nomixer",
  "lib/src/services/brush_stroke_dabs.dart",
  "      _mixer.mark(),\n",
  ""
 ],
 [
  "nodynamics",
  "lib/src/services/brush_stroke_dabs.dart",
  "      ?_dynamics.mark(),\n",
  ""
 ],
 [
  "nosecond",
  "lib/src/services/brush_stroke_dabs.dart",
  "      ?_secondStroke?.mark(),\n",
  ""
 ],
 [
  "nolaid",
  "lib/src/services/brush_stroke_dabs.dart",
  "    laid.length = from;\n",
  ""
 ],
 [
  "noat",
  "lib/src/services/brush_stroke_dabs.dart",
  "    _at = at;\n    _directionDegrees = direction;\n    _last = last;\n    for",
  "    _directionDegrees = direction;\n    _last = last;\n    for"
 ],
 [
  "nodir",
  "lib/src/services/brush_stroke_dabs.dart",
  "    _directionDegrees = direction;\n    _last = last;\n    for",
  "    _last = last;\n    for"
 ],
 [
  "nolast",
  "lib/src/services/brush_stroke_dabs.dart",
  "    _last = last;\n    for",
  "    for"
 ],
 [
  "reread",
  "lib/src/services/takes_back.dart",
  "    _thrown.removeRange(0, _read);\n    _read = 0;\n",
  "    _read = 0;\n"
 ],
 [
  "stillmarked",
  "lib/src/services/takes_back.dart",
  "      _read = 0;\n      _marked = false;",
  "      _read = 0;"
 ],
 [
  "backread",
  "lib/src/services/takes_back.dart",
  "      _read = 0;\n      _marked = false;",
  "      _marked = false;"
 ],
 [
  "notouch",
  "lib/src/services/brush_live_stroke_rasterizer.dart",
  "final back = _ahead..forEach(_touch);",
  "final back = _ahead;"
 ],
 [
  "noregion",
  "lib/src/services/brush_live_stroke_rasterizer.dart",
  "    back.forEach(lay);\n",
  ""
 ],
 [
  "allkept",
  "lib/src/services/brush_live_stroke_rasterizer.dart",
  "      kept = _engineDabs.length + _engineRubs.length;\n      keptSteps",
  "      kept = 1 << 30;\n      keptSteps"
 ],
 [
  "stepskept",
  "lib/src/services/brush_live_stroke_rasterizer.dart",
  "      keptSteps = _mixSteps.length;",
  "      keptSteps = _mixSteps.length + ahead.length;"
 ],
 [
  "nostepback",
  "lib/src/services/brush_live_stroke_rasterizer.dart",
  "    _mixStepsTaken -= _mixSteps.length - keptSteps;\n",
  ""
 ],
 [
  "noback",
  "lib/src/services/brush_live_stroke_rasterizer.dart",
  "        takesBack: back.isNotEmpty,",
  "        takesBack: false,"
 ],
 [
  "oldviews",
  "lib/src/services/brush_live_stroke_rasterizer.dart",
  "    if (back.isNotEmpty || ahead.isNotEmpty) {\n      _viewsAt = null;\n    }\n",
  ""
 ],
 [
  "aheadgone",
  "lib/src/services/brush_live_stroke_rasterizer.dart",
  "          _ahead.add(plan);\n",
  ""
 ],
 [
  "nofinish",
  "lib/src/ui/canvas/brush_edit/brush_edit_press.dart",
  "    _state._stroke.finishTheCurve();\n",
  ""
 ],
 [
  "notdropped",
  "lib/src/ui/canvas/brush_edit/brush_edit_stroke.dart",
  "    _state._overlay.looksAhead(null);\n    _goesThrough(_curve",
  "    _goesThrough(_curve"
 ],
 [
  "nolook",
  "lib/src/ui/canvas/brush_edit/brush_edit_stroke.dart",
  "    _state._overlay.looksAhead(ahead);\n",
  ""
 ],
 [
  "nothing",
  "lib/src/ui/canvas/brush_edit/brush_edit_overlay.dart",
  "      _aheadIsShown &&\n",
  ""
 ],
 [
  "notshown",
  "lib/src/ui/canvas/brush_edit/brush_edit_overlay.dart",
  "    _ahead = to;\n    _aheadIsShown = false;",
  "    _ahead = to;"
 ],
 [
  "always",
  "lib/src/ui/canvas/brush_edit/brush_edit_overlay.dart",
  "    if (to == null && _ahead == null) {\n      return;\n    }\n",
  ""
 ],
 [
  "stays",
  "lib/src/ui/canvas/brush_edit/brush_edit_overlay.dart",
  "    _state._pendingOverlayDabs.clear();\n    _ahead = null;\n    _aheadIsShown = true;",
  "    _state._pendingOverlayDabs.clear();"
 ],
 [
  "unsheet",
  "lib/src/ui/canvas/brush_edit/brush_edit_overlay.dart",
  "      ?..looksAhead(to)\n      ..lays();",
  "      ?..lays();"
 ],
 [
  "nowalkon",
  "lib/src/ui/sheet/sheet_stroke_across.dart",
  "      if (!plane.walks && to != null && plane.isNearing(to.position)) {",
  "      if (false) {"
 ],
 [
  "sheetnone",
  "lib/src/ui/sheet/sheet_stroke_across.dart",
  "      plane.looksAhead(to);\n",
  ""
 ],
 [
  "sheetwaits",
  "lib/src/ui/sheet/sheet_stroke_across.dart",
  "(_waiting.isNotEmpty || !_aheadIsShown)",
  "_waiting.isNotEmpty"
 ],
 [
  "sheetcomes",
  "lib/src/ui/sheet/sheet_stroke_across.dart",
  "    _comes = _comes || _ahead.any(_reachesTheWindow);\n",
  ""
 ],
 [
  "sheetlays",
  "lib/src/ui/sheet/sheet_stroke_across.dart",
  "    on?.lay(List.of(_waiting), ahead: _ahead);",
  "    on?.lay(List.of(_waiting));"
 ],
 [
  "roundscorner",
  "lib/src/ui/canvas/brush_edit/brush_edit_stroke.dart",
  "      if (index < way.length - 1) {",
  "      if (index < 0) {"
 ],
 [
  "turnseach",
  "lib/src/ui/canvas/brush_edit/brush_edit_stroke.dart",
  "      if (index < way.length - 1) {",
  "      if (index < way.length) {"
 ],
 [
  "postcurved",
  "lib/src/ui/canvas/brush_edit/brush_edit_stroke.dart",
  "_curve?.points ?? drawn;",
  "drawn;"
 ],
 [
  "rawlaid",
  "lib/src/ui/canvas/brush_edit/brush_edit_stroke.dart",
  "identical(corrected, went) ? drawn : corrected;",
  "corrected;"
 ],
 [
  "goeson",
  "lib/src/services/stroke_curve.dart",
  "    _stands = _last;\n    _moved = false;",
  "    _stands = _last;"
 ],
 [
  "off",
  "lib/src/models/app_input_settings.dart",
  "json['curvesFastStrokes'] as bool? ?? true",
  "json['curvesFastStrokes'] as bool? ?? false"
 ]
];
const only=process.argv.slice(2);
const status=()=>spawnSync('git',['status','--short','--','lib','test'],{encoding:'utf8'}).stdout.trim();
if(status()){console.log('lib or test is not clean:\n'+status());process.exit(1)}
const read=f=>fs.readFileSync(f,'utf8');
for(const [n,f,a] of muts){const c=read(f).replace(/\r\n/g,'\n').split(a).length-1;if(c!==1){console.log('ANCHOR',n,'stands',c,'times');process.exit(1)}}
const run=n=>{const r=spawnSync('flutter',['test','--no-pub','-j','4','-r','expanded',...tests],{encoding:'utf8',maxBuffer:1<<28,timeout:1200000});
 const log=(r.stdout||'')+(r.stderr||'');
 const red=[...new Set([...log.matchAll(/: (.*) \[E\]/g)].map(m=>m[1].slice(0,80)))];
 const comp=red.length===0&&r.status!==0?' DID NOT COMPILE OR TIMED OUT':'';
 console.log(new Date().toTimeString().slice(0,5),n,r.status===0?'GREEN (lives)':'red'+comp,'|',red.slice(0,3).join(' ; '));return r.status};
if(run('none')!==0){console.log('the tests are red as they are');process.exit(1)}
for(const [n,f,a,b] of muts){if(only.length&&!only.includes(n))continue;const was=read(f);
 const t=was.replace(/\r\n/g,'\n').replace(a,()=>b);fs.writeFileSync(f,was.includes('\r\n')?t.replace(/\n/g,'\r\n'):t);
 try{run(n)}finally{fs.writeFileSync(f,was)}}
console.log('left:',status()||'clean');
