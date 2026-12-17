import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {runInNewContext} from "node:vm";
const bundle=readFileSync("../app/build/generated/pi/pi.js","utf8");
async function turn(options,model) {
  const ctx={oloInput:()=>JSON.stringify({session:{},effects:["下雪"],question:"你好",...options}),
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
  const session={tokens:7100,turns:[["1","甲"],["2","乙"],["3","丙"],["4","丁"]]};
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

test("adaptive token budget, context metadata and disabled compression",async()=>{
  const session={turns:Array.from({length:16},()=>["早","早"])};
  const a=await turn({session},()=>({content:"答",usage:{total_tokens:3400},context_window:4096}));
  assert.equal(a.session.compactions,0);
  assert.equal(a.session.tokens,3400);
  const b=await turn({session:a.session},()=>({content:"答"}));
  assert.equal(b.session.compactions,1);
  const c=await turn({session:a.session,compact:false},()=>({content:"答"}));
  assert.equal(c.session.compactions,0);
  const long=await turn({session:{turns:[["长".repeat(5000),"答"]]}},()=>({content:"好"}));
  assert.equal(long.session.compactions,1);
});

const edit=(action,id,quote)=>({tool_calls:[{function:{name:"manage_memory",
  arguments:JSON.stringify({action,id,quote,reply:"好的"})}}]});
test("automatic notes can be added, corrected and forgotten without touching manual notes",async()=>{
  const first=await turn({autoMemory:true,question:"我喜欢绿茶。"},p=>{
    assert.equal(p.tools[0].function.name,"manage_memory");
    return edit("remember",0,"我喜欢绿茶");
  });
  assert.deepEqual(first.session.facts,["我喜欢绿茶"]);
  const next=await turn({autoMemory:true,question:"我现在喜欢咖啡",session:first.session},p=>{
    assert.match(p.messages[0].content,/绿茶/);
    return edit("update",1,"我现在喜欢咖啡");
  });
  assert.deepEqual(next.session.facts,["我现在喜欢咖啡"]);
  assert.ok(!JSON.stringify(next.session).includes("绿茶"));
  next.session.summary="用户喜欢咖啡";
  const gone=await turn({autoMemory:true,question:"忘记我的饮品喜好",session:next.session},()=>edit("forget",1,"忘记我的饮品喜好"));
  assert.deepEqual(gone.session.facts,[]);
  assert.ok(!JSON.stringify(gone.session).includes("咖啡"));
  const off=await turn({session:first.session},p=>{
    assert.ok(!p.tools);assert.ok(!p.messages[0].content.includes("绿茶"));
    return {content:"早上好"};
  });
  assert.deepEqual(off.session.facts,first.session.facts);
});
test("no invented, duplicate, secret or out-of-range writes",async()=>{
  for(const [question,action,id,quote] of [["你好","remember",0,"我叫小明"],["我喜欢绿茶","remember",0,"我喜欢绿茶"],
    ["我的密码是ABC","remember",0,"我的密码是ABC"],["忘记所有","forget",2,"忘记所有"]]){
    const r=await turn({autoMemory:true,session:{facts:["我喜欢绿茶"]},question},()=>edit(action,id,quote));
    assert.deepEqual(r.session.facts,["我喜欢绿茶"]);
    assert.equal(r.memoryAction,"");
  }
  await assert.rejects(turn({tools:true},()=>edit("remember",0,"你好")));
});
