// SPDX-License-Identifier: MIT
// Transport-independent experiment runner. It has no endpoint, credentials or HTTP implementation.
import fs from "node:fs";
import {spawn} from "node:child_process";
import {once} from "node:events";
import {createInterface} from "node:readline";
import {tmpdir} from "node:os";
import path from "node:path";
import {fileURLToPath} from "node:url";

const folder = path.dirname(fileURLToPath(import.meta.url));
const casesPath = path.join(folder, "design/cases.json");
export const cases = JSON.parse(fs.readFileSync(casesPath, "utf8")).cases;
const manual = JSON.parse(fs.readFileSync(path.join(folder, "manual.json"), "utf8"));
const additional = ["D01", "D03", "D05", "D07", "D08", "D09", "D13", "D14"];
const orders = ["DPA", "DAP", "PDA", "PAD", "ADP", "APD"];

function check(ok, problem) {
  if (!ok) throw new Error(problem);
}
export const schedule = cases.flatMap(({id}, i) => {
  const index = additional.indexOf(id);
  const arms = orders[i % 6].split("");
  if (index >= 0) arms.splice(arms.indexOf("A") + index % 2, 0, "C");
  return arms.map(arm => ({id, arm}));
});
check(cases.length === 18 && manual.length === 18 && schedule.length === 62, "wrong inventory");

function directRequest(task, item) {
  const content = task.arm === "D" ? item.question : manual.find(x => x.id === task.id).content;
  return {
    model: "deepseek-flash", thinking: {type: "enabled"}, reasoning_effort: "low",
    stream: false, max_tokens: 1024, messages: [{role: "user", content}]
  };
}
function validateRequest(body, item, automatic) {
  check(body.model === "deepseek-flash" && body.thinking.type === "enabled"
        && body.reasoning_effort === "low" && body.max_tokens === 1024 && body.stream === false,
        "request controls changed");
  check(Object.keys(body).every(k => ["model", "thinking", "reasoning_effort", "max_tokens",
    "stream", "messages", "tools"].includes(k)), "unexpected provider field");
  check(body.messages.filter(m => m.role === "user").length === 1, "user count");
  const question = body.messages.find(m => m.role === "user").content;
  check(automatic ? question === item.question : question.endsWith(item.question), "question changed");
  check(body.messages.every(m => ["system", "user", "assistant", "tool"].includes(m.role)),
        "unexpected speaker");
  check((body.tools || []).every(t => t.type === "function" &&
    ["document_find", "calendar_list", "calculate"].includes(t.function.name)), "unexpected schema");
  check(automatic || !body.tools, "direct request contains tools");
  const wire = JSON.stringify(body);
  check(Buffer.byteLength(wire) < 32768 && !/https?:\/\/|Bearer |@|github_pat_|sk-proj-|AIza|witness_ids|reference_note_id|acceptable/i.test(wire),
        "unexpected payload");
}
function project(message, alias) {
  // Pick visible fields explicitly. Never copy opaque continuation text to a result file.
  const output = {role: message.role, content: message.content ?? null};
  if (message.tool_call_id) output.tool_call_id = alias(message.tool_call_id);
  if (message.tool_calls?.length) {
    output.tool_calls = message.tool_calls.map(call => ({
      id: alias(call.id), type: "function",
      function: {name: call.function.name, arguments: call.function.arguments}
    }));
  }
  check(!/<\/?think>|github_pat_|sk-proj-|AIza|reasoning_content/i.test(JSON.stringify(output)),
        "answer outside fixture contract");
  return output;
}
export async function run(task, bin, send) {
  const {id, arm} = task;
  const item = cases.find(c => c.id === id);
  const automatic = arm === "A" || arm === "C";
  const result = {id, arm, calls: [], state: "failure", denied: 0};
  const aliases = new Map();
  const alias = id => {
    check(typeof id === "string" && id.length, "missing tool call ID");
    if (!aliases.has(id)) aliases.set(id, "c" + (aliases.size + 1));
    return aliases.get(id);
  };
  const opaque = [];
  let start;
  const replyFor = async body => {
    if (start === undefined) start = performance.now();
    validateRequest(body, item, automatic);
    const previous = body.messages.filter(m => m.role === "assistant");
    check(previous.length === opaque.length && previous.every((m,i) =>
      (m.reasoning_content || "") === opaque[i]), "provider continuation changed");
    const request = {messages: body.messages.map(m => project(m, alias))};
    if (body.tools) request.tools = body.tools;
    const call = {request};
    result.calls.push(call);
    check(result.calls.length <= (automatic ? 4 : 1), "too many steps");
    const obs = await send(body, task, result.calls.length);
    call.ms = obs.ms;
    call.status = obs.status;
    if (obs.status !== 200 || !obs.data) return null;
    const {choices, usage} = obs.data;
    const choice = choices[0];
    const msg = choice.message;
    const finish = choice.finish_reason;
    check(msg.role === "assistant" && typeof finish === "string", "malformed response");
    check(Number.isInteger(usage.prompt_tokens) && Number.isInteger(usage.completion_tokens),
          "missing usage");
    call.prompt = usage.prompt_tokens;
    call.reply = usage.completion_tokens;
    call.cached = usage.prompt_cache_hit_tokens ?? null;
    call.finish = finish;
    call.message = project(msg, alias);
    call.continuation = Boolean(msg.reasoning_content);
    if (msg.tool_calls?.length) opaque.push(msg.reasoning_content || "");
    return obs.data;
  };
  if (!automatic) {
    const response = await replyFor(directRequest(task, item));
    const last = result.calls.at(-1);
    result.state = !response ? "failure" : last.finish === "stop" ? "complete" : "incomplete";
  } else {
    const home = fs.mkdtempSync(path.join(tmpdir(), "vey-case-"));
    const child = spawn("/usr/bin/sandbox-exec", [
      "-p", "(version 1) (allow default) (deny network*)",
      path.resolve(bin, "host-" + arm), casesPath, id, home
    ], {cwd: home, env: {CFFIXED_USER_HOME: home, HOME: home, TMPDIR: home, LC_ALL: "en_US.UTF-8"},
        stdio: ["pipe", "pipe", "ignore"]});
    const exited = once(child, "exit");
    const reader = createInterface({input: child.stdout, crlfDelay: Infinity});
    const timeout = setTimeout(() => child.kill(), 380000);
    try {
      let done = false;
      for await (const line of reader) {
        const event = JSON.parse(line);
        check(!done, "unexpected extra event");
        if (event.event === "request") {
          check(event.step === result.calls.length + 1, "request out of order");
          const response = await replyFor(event.body);
          child.stdin.write(JSON.stringify(response ?? {stop: true}) + "\n");
        } else {
          check(event.event === "end" && event.steps === result.calls.length, "unexpected trial end");
          result.denied = event.denied;
          result.state = event.state;
          done = true;
        }
      }
      const [code] = await exited;
      check(code === 0 && done && result.calls.length > 0, "host did not finish");
    } finally {
      clearTimeout(timeout);
      reader.close();
      if (child.exitCode === null && child.signalCode === null) child.kill();
      await exited;
      fs.rmSync(home, {recursive:true, force:true});
    }
  }
  result.elapsed = Math.round(performance.now() - start);
  return result;
}
