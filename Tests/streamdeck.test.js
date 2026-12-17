const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const path = require("node:path");
const root = path.join(__dirname, "../streamdeck-plugin/com.oguz.stanza.sdPlugin");
const {keySvg} = require(path.join(root, "key-art.js"));
const now = 1893456000;
const epoch = 978307200;
const state = {state:"sitting", posture:"standing", currentSeconds:100, savedAt:now-epoch-5, isRunning:true};
function read(s) {
  const context = {
    require: name => name === "node:fs" ? {readFileSync:()=>JSON.stringify(s)} :
      name === "./key-art.js" ? {keySvg} : require(name),
    process:{argv:[]}, WebSocket:class {}, setInterval:()=>{}, Date:{now:()=>now*1000}
  };
  return vm.runInNewContext(fs.readFileSync(path.join(root, "plugin.js"), "utf8") + "\nreadStanzaState()",context);
}
test("deadline wins over the legacy estimate",()=>{
  assert.equal(read(state).secondsLeft,95);
  assert.equal(read({...state,deadline:now-epoch+42.25}).secondsLeft,43);
});
test("app quit and stale state show a launch key",()=>{
  assert.equal(read({...state,appRunning:false}).mode,"off");
  assert.equal(read({...state,savedAt:now-epoch-31}).mode,"off");
});
test("pause retains posture and away is distinct",()=>{
  const paused = read({...state,wasPaused:true});
  assert.equal(paused.phase,"standing");
  assert.equal(paused.secondsLeft,100);
  assert.equal(read({...state,state:"standing"}).mode,"away");
  assert.equal(keySvg(paused).match(/<g transform=/g).length,2);
});
test("time format and completed break color",()=>{
  const svg=keySvg({mode:"away",secondsLeft:-3723,total:300});
  assert.match(svg,/>\+1:02:03</);
  assert.match(svg,/#9AB5FF/);
  assert.match(keySvg({mode:"sitting",secondsLeft:-120,total:1500}),/>\+02:00</);
  assert.match(keySvg({mode:"sitting",secondsLeft:120,total:1500}),/>02:00</);
});
