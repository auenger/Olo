import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {runInNewContext} from "node:vm";
const bundle=readFileSync("../app/build/generated/pi/pi.js","utf8");
async function turn(options,model) {
  const ctx={oloInput:()=>JSON.stringify({session:{},limit:4,effects:["下雪"],question:"你好",...options}),
    oloModel:q=>JSON.stringify(model(JSON.parse(q)))};
  runInNewContext(bundle,ctx);
  return JSON.parse(await ctx.oloTurn());
}
test("Pi history and persona",async()=>{
  const {session}=await turn({},()=>({content:"早上好"}));
  const res=await turn({session,memory:"白猫",persona:"叫我老板"},({messages:m})=>{
    assert.equal(m[2].content,"早上好"); assert.match(m[0].content,/老板/);assert.match(m[0].content,/白猫/);
    return {content:"老板早"};
  });
  assert.equal(res.session.turns.length,2);
});
test("summary and recent turns",async()=>{
  const session={turns:[["1","甲"],["2","乙"],["3","丙"],["4","丁"]]};
  const res=await turn({session},({messages:m,max_tokens})=>{
    if(max_tokens) return {content:"前情"};
    assert.match(m[0].content,/前情/);assert.equal(m[1].content,"3");return {content:"结束"};
  });
  assert.equal(res.session.compactions,1);
  const fallback=await turn({session},({max_tokens})=>max_tokens?{}:{content:"继续"});
  assert.equal(fallback.session.turns.length,5);
  assert.ok(fallback.compactFailed);
});
test("Pi validates and dispatches Olo tool",async()=>{
  const call=name=>({tool_calls:[{function:{name:"play_expression",arguments:JSON.stringify({name,reply:"下雪啦"})}}]});
  const res=await turn({tools:true},()=>call("下雪"));
  assert.equal(res.cue,"下雪");
  await assert.rejects(turn({tools:true},()=>call("未知")));
  await assert.rejects(turn({},()=>call("下雪")));
});
