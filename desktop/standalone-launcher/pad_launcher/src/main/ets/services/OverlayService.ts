// SPDX-License-Identifier: Apache-2.0
// Background-safe helpers for the floating overlay windows. The desktop page
// stops painting while a float window is focused, so chat, transcription and
// note storage must not depend on that page's UI thread.

import preferences from '@ohos.data.preferences';
import http from '@ohos.net.http';
import fs from '@ohos.file.fs';
import common from '@ohos.app.ability.common';
import process from '@ohos.process';
import deviceInfo from '@ohos.deviceInfo';
import util from '@ohos.util';
import { BusinessError } from '@ohos.base';
import hilog from '@ohos.hilog';

export interface OverlayMessage {
  id: number;
  role: string;
  content: string;
}

export interface OverlayNote {
  id: number;
  text: string;
  time: string;
  done: boolean;
  important: boolean;
  category: number;
  audio: string;
  tags?: string[];
  aiTitle?: string;
  aiBrief?: string;
  polished?: string;
  todos?: string[];
  scene?: string;
}

export interface OverlayInsight {
  tags: string[];
  title: string;
  brief: string;
  polished: string;
  todos: string[];
  scene: string;
}

export interface OverlayConfig {
  baseUrl: string;
  apiKey: string;
  model: string;
  systemPrompt: string;
  transcribeBase: string;
  transcribeModel: string;
  contextEnabled: boolean;
}

export interface OverlayChatResult {
  reply: string;
  error: string;
  workspace?: string;
}

export interface OverlayWindowInfo {
  mainApp: string;
  scene: string;
  sceneHint: string;
  capsuleNotes: number;
  latestCapsule: string;
}

export interface OverlayToolResult {
  ok: boolean;
  content: string;
  display: string;
  workspace?: string;
}

interface OverlayToolCallFunction {
  name?: string;
  arguments?: string;
}

interface OverlayToolCall {
  id?: string;
  type?: string;
  function?: OverlayToolCallFunction;
}

interface OverlayAssistantMessage {
  content?: string;
  tool_calls?: OverlayToolCall[];
}

interface OverlayChatChoice {
  message?: OverlayAssistantMessage;
}

interface OverlayChatCompletion {
  choices?: OverlayChatChoice[];
}

interface OverlayChatMessage {
  role: string;
  content: string;
  tool_calls?: OverlayToolCall[];
  tool_call_id?: string;
}

interface OverlayToolArguments {
  command?: string;
  path?: string;
  content?: string;
  append?: boolean;
  workspace?: string;
}

interface OverlayWorkspaceModule {
  kind?: string;
  title?: string;
  value?: string;
  unit?: string;
  items?: string[];
  columns?: string[];
  rows?: string[][];
}

interface OverlayWorkspaceSpec {
  title?: string;
  subtitle?: string;
  modules?: OverlayWorkspaceModule[];
}

interface OverlayHttpResult {
  status: number;
  message?: OverlayAssistantMessage;
  error: string;
}

const SIDEBAR_TOOLS_JSON = '[{"type":"function","function":{"name":"execute_cmd","description":"在 Revolution III 系统上执行一条命令，返回命令、退出码、stdout 与 stderr，便于查看真实系统状态。只允许只读命令（ls / cat / pwd / uname / date / ps / df / free / head / tail / grep / find 等），禁止串联、重定向与子命令。超时 15 秒。","parameters":{"type":"object","properties":{"command":{"type":"string","description":"要执行的完整命令，例如 uname -a 或 ls /data"}},"required":["command"]}}},{"type":"function","function":{"name":"read_window","description":"读取当前 TNT 桌面窗口状态：主窗口应用、场景布局、闪念胶囊数量与最新一条内容。无参数。","parameters":{"type":"object","properties":{}}}},{"type":"function","function":{"name":"write_file","description":"把文本写入工作区文件，相对路径基于工作区根目录解析，只允许写工作区内路径。返回最终绝对路径与字节数。","parameters":{"type":"object","properties":{"path":{"type":"string","description":"目标文件路径，例如 notes/demo.md"},"content":{"type":"string","description":"写入的文本内容"},"append":{"type":"boolean","description":"为 true 时追加到文件末尾，否则覆盖"}},"required":["path","content"]}}},{"type":"function","function":{"name":"compose_workspace","description":"把真实数据组装成一张临时工作台浮窗，用完关闭即销毁。kind 支持 metric（value+unit）、list（items）、table（columns+rows）、text（value）、clock。数据必须来自 execute_cmd / read_window 的真实结果或已有记录，不得编造；缺数据时如实写明未获取。","parameters":{"type":"object","properties":{"title":{"type":"string","description":"工作台标题"},"subtitle":{"type":"string","description":"副标题，可选"},"modules":{"type":"array","description":"1 到 10 个模块，按顺序自上而下排列","items":{"type":"object","properties":{"kind":{"type":"string","description":"metric | list | table | text | clock"},"title":{"type":"string"},"value":{"type":"string","description":"metric / text 的内容"},"unit":{"type":"string","description":"metric 的单位"},"items":{"type":"array","items":{"type":"string"}},"columns":{"type":"array","items":{"type":"string"}},"rows":{"type":"array","items":{"type":"array","items":{"type":"string"}}}},"required":["kind","title"]}}},"required":["title","modules"]}}}]';

const SIDEBAR_TOOL_HINT =
  '\n\n你可以调用系统工具：execute_cmd 执行命令、read_window 读取桌面窗口状态、write_file 写入工作区文件。需要真实系统信息时先调用工具取得结果再回答，不得凭空猜测。';

const SIDEBAR_SAFE_COMMANDS: string[] = ['ls', 'cat', 'pwd', 'uname', 'date', 'df', 'free',
  'ps', 'id', 'echo', 'head', 'tail', 'grep', 'find', 'stat', 'du', 'uptime', 'wc', 'which', 'file'];
const SIDEBAR_ROUND_LIMIT = 5;

export const OVERLAY_NOTE_FILE = 'duo_flash_capsules.json';
export const OVERLAY_CONFIG_STORE = 'duo_ai_settings';

const DEFAULT_PROMPT =
  '你是 Revolution III 桌面里的 AI 助手，回答简洁、直接、可执行。优先使用中文。';

export function overlayMessageId(): number {
  return Date.now() * 1000 + Math.floor(Math.random() * 1000);
}

function stripSlash(url: string): string {
  return url.trim().replace(/\/+$/, '');
}

export class OverlayService {
  private static storePromise: Promise<preferences.Preferences> | undefined;

  static defaultConfig(): OverlayConfig {
    return {
      baseUrl: '',
      apiKey: '',
      model: 'gpt-4o-mini',
      systemPrompt: DEFAULT_PROMPT,
      transcribeBase: '',
      transcribeModel: 'whisper-1',
      contextEnabled: false
    };
  }

  private static openStore(ctx: common.Context): Promise<preferences.Preferences> {
    if (OverlayService.storePromise === undefined) {
      OverlayService.storePromise = preferences.getPreferences(ctx, OVERLAY_CONFIG_STORE);
    }
    return OverlayService.storePromise;
  }

  static async loadConfig(ctx: common.Context): Promise<OverlayConfig> {
    const config: OverlayConfig = OverlayService.defaultConfig();
    try {
      const store = await OverlayService.openStore(ctx);
      config.baseUrl = (await store.get('base_url', config.baseUrl)) as string;
      config.apiKey = (await store.get('api_key', config.apiKey)) as string;
      config.model = (await store.get('model', config.model)) as string;
      config.systemPrompt = (await store.get('system_prompt', config.systemPrompt)) as string;
      config.transcribeBase = (await store.get('transcribe_base', config.transcribeBase)) as string;
      config.transcribeModel = (await store.get('transcribe_model', config.transcribeModel)) as string;
      config.contextEnabled = (await store.get('context_enabled', config.contextEnabled)) as boolean;
    } catch (error) {
      hilog.warn(0x0000, 'R3OVL', 'loadConfig failed: %{public}s',
        (error as BusinessError).message || 'unknown');
    }
    return config;
  }

  static async saveConfig(ctx: common.Context, config: OverlayConfig): Promise<void> {
    const store = await OverlayService.openStore(ctx);
    await store.put('base_url', config.baseUrl);
    await store.put('api_key', config.apiKey);
    await store.put('model', config.model);
    await store.put('system_prompt', config.systemPrompt);
    await store.put('transcribe_base', config.transcribeBase);
    await store.put('transcribe_model', config.transcribeModel);
    await store.put('context_enabled', config.contextEnabled);
    await store.flush();
  }

  private static apiRoot(baseUrl: string): string {
    const trimmed = stripSlash(baseUrl);
    return trimmed.endsWith('/v1') ? trimmed : `${trimmed}/v1`;
  }

  static chat(config: OverlayConfig, history: OverlayMessage[], text: string,
    ctx?: common.Context, windowInfo?: OverlayWindowInfo): Promise<OverlayChatResult> {
    const content = text.trim().slice(0, 4000);
    if (content.length === 0) {
      return Promise.resolve({ reply: '', error: '' });
    }
    if (stripSlash(config.baseUrl).length === 0 || config.apiKey.trim().length === 0) {
      return Promise.resolve({ reply: '', error: '请先在设置里填写 API 地址和 Key' });
    }
    const basePrompt = config.systemPrompt.trim() || DEFAULT_PROMPT;
    const messages: OverlayChatMessage[] = [];
    messages.push({ role: 'system', content: `${basePrompt}${SIDEBAR_TOOL_HINT}` });
    for (const item of history.slice(-20)) {
      messages.push({ role: item.role, content: item.content });
    }
    messages.push({ role: 'user', content: content });
    return OverlayService.runChatLoop(config, messages, ctx, windowInfo);
  }

  private static buildChatPayload(config: OverlayConfig, messages: OverlayChatMessage[],
    toolsEnabled: boolean): string {
    const tools = toolsEnabled ? `,"tools":${SIDEBAR_TOOLS_JSON},"tool_choice":"auto"` : '';
    return `{"model":${JSON.stringify(config.model)},"messages":${JSON.stringify(messages)},"stream":false${tools}}`;
  }

  private static postChat(config: OverlayConfig, payload: string): Promise<OverlayHttpResult> {
    const request = http.createHttp();
    return new Promise<OverlayHttpResult>((resolve) => {
      request.request(`${OverlayService.apiRoot(config.baseUrl)}/chat/completions`, {
        method: http.RequestMethod.POST,
        header: {
          'Content-Type': 'application/json',
          'Authorization': `Bearer ${config.apiKey}`
        },
        extraData: payload,
        expectDataType: http.HttpDataType.STRING
      }).then((response) => {
        if (response.responseCode < 200 || response.responseCode >= 300) {
          resolve({ status: response.responseCode, error: `请求失败：HTTP ${response.responseCode}` });
          return;
        }
        try {
          const raw = typeof response.result === 'string' ? response.result : JSON.stringify(response.result);
          const parsed = JSON.parse(raw) as OverlayChatCompletion;
          const choice = parsed.choices !== undefined && parsed.choices.length > 0
            ? parsed.choices[0] : undefined;
          if (choice === undefined || choice.message === undefined) {
            resolve({ status: response.responseCode, error: '无法解析 AI 返回内容' });
            return;
          }
          resolve({ status: response.responseCode, message: choice.message, error: '' });
        } catch (error) {
          resolve({ status: response.responseCode, error: '无法解析 AI 返回内容' });
        }
      }).catch((error: BusinessError) => {
        resolve({ status: 0, error: `请求失败：${error.message || '网络错误'}` });
      }).finally(() => {
        try {
          request.destroy();
        } catch (error) {
        }
      });
    });
  }

  private static parseToolArguments(argsJson: string): OverlayToolArguments {
    const empty: OverlayToolArguments = {};
    try {
      const raw = argsJson.trim().length > 0 ? argsJson : '{}';
      const parsed = JSON.parse(raw) as OverlayToolArguments;
      return parsed !== null && parsed !== undefined ? parsed : empty;
    } catch (error) {
      return empty;
    }
  }

  private static async runChatLoop(config: OverlayConfig, messages: OverlayChatMessage[],
    ctx: common.Context | undefined, windowInfo: OverlayWindowInfo | undefined): Promise<OverlayChatResult> {
    const trace: string[] = [];
    let workspace = '';
    let toolsEnabled = true;
    for (let round = 0; round <= SIDEBAR_ROUND_LIMIT; round++) {
      const payload = OverlayService.buildChatPayload(config, messages, toolsEnabled);
      const result = await OverlayService.postChat(config, payload);
      if (result.message === undefined) {
        // A 4xx often means the endpoint rejects tools; retry once without them.
        if (toolsEnabled && result.status >= 400 && result.status < 500) {
          toolsEnabled = false;
          continue;
        }
        return { reply: trace.join('\n'), error: result.error, workspace: workspace };
      }
      const message = result.message;
      const content = typeof message.content === 'string' ? message.content : '';
      const calls = message.tool_calls !== undefined ? message.tool_calls : [];
      if (calls.length === 0) {
        const reply = trace.length > 0 ? `${trace.join('\n')}\n\n${content}` : content;
        return { reply: reply.length > 0 ? reply : '（没有返回内容）', error: '', workspace: workspace };
      }
      if (round >= SIDEBAR_ROUND_LIMIT) {
        trace.push(`[限制] 已达到 ${SIDEBAR_ROUND_LIMIT} 轮工具调用上限，停止继续调用`);
        const reply = trace.length > 0 ? `${trace.join('\n')}\n\n${content}` : content;
        return { reply: reply.length > 0 ? reply : '（已停止工具调用）', error: '', workspace: workspace };
      }
      messages.push({ role: 'assistant', content: content, tool_calls: calls });
      for (let index = 0; index < calls.length; index++) {
        const call = calls[index];
        const name = call.function !== undefined && call.function.name !== undefined
          ? call.function.name : '';
        const argsJson = call.function !== undefined && call.function.arguments !== undefined
          ? call.function.arguments : '{}';
        const args = OverlayService.parseToolArguments(argsJson);
        let preview = '';
        if (name === 'execute_cmd') {
          preview = (args.command ?? '').slice(0, 120);
        } else if (name === 'write_file') {
          preview = (args.path ?? '').slice(0, 120);
        }
        trace.push(`[工具] ${name}${preview.length > 0 ? ` · ${preview}` : ''}`);
        const toolResult = await OverlayService.executeTool(ctx, name, args, argsJson, windowInfo);
        if (toolResult.workspace !== undefined && toolResult.workspace.length > 0) {
          workspace = toolResult.workspace;
        }
        trace.push(`[结果] ${toolResult.display}`);
        const id = call.id !== undefined && call.id.length > 0 ? call.id : `call_${round}_${index}`;
        messages.push({ role: 'tool', tool_call_id: id, content: toolResult.content });
      }
    }
    return { reply: trace.join('\n'), error: '', workspace: workspace };
  }

  private static executeTool(ctx: common.Context | undefined, name: string, args: OverlayToolArguments,
    argsJson: string, windowInfo: OverlayWindowInfo | undefined): Promise<OverlayToolResult> {
    if (name === 'execute_cmd') {
      return OverlayService.toolExecuteCmd(args.command ?? '', ctx);
    }
    if (name === 'read_window') {
      return Promise.resolve(OverlayService.toolReadWindow(windowInfo));
    }
    if (name === 'write_file') {
      return Promise.resolve(OverlayService.toolWriteFile(ctx, args.path ?? '',
        args.content ?? '', args.append === true));
    }
    if (name === 'compose_workspace') {
      return Promise.resolve(OverlayService.toolComposeWorkspace(argsJson));
    }
    const text = `未知工具：${name}`;
    return Promise.resolve({ ok: false, content: text, display: text });
  }

  private static toolFailure(text: string): OverlayToolResult {
    return { ok: false, content: text, display: text };
  }

  private static clampString(value: string, max: number): string {
    return value.trim().slice(0, max);
  }

  private static clampList(value: string[] | undefined, max: number, maxChars: number): string[] {
    const out: string[] = [];
    if (value === undefined) {
      return out;
    }
    for (const item of value.slice(0, max)) {
      out.push(OverlayService.clampString(`${item}`, maxChars));
    }
    return out;
  }

  private static toolComposeWorkspace(argsJson: string): OverlayToolResult {
    let spec: OverlayWorkspaceSpec | undefined = undefined;
    try {
      spec = JSON.parse(argsJson) as OverlayWorkspaceSpec;
    } catch (error) {
      return OverlayService.toolFailure('工作台规范不是合法 JSON');
    }
    if (spec === undefined || spec.modules === undefined || spec.modules.length === 0) {
      return OverlayService.toolFailure('工作台至少需要一个模块');
    }
    const title = OverlayService.clampString(spec.title !== undefined ? spec.title : '临时工作台', 60);
    const subtitle = OverlayService.clampString(spec.subtitle !== undefined ? spec.subtitle : '', 120);
    const modules: string[] = [];
    for (const module of spec.modules.slice(0, 10)) {
      const kindRaw = module.kind !== undefined ? module.kind.trim() : 'text';
      const kind = ['metric', 'list', 'table', 'text', 'clock'].includes(kindRaw) ? kindRaw : 'text';
      const moduleTitle = OverlayService.clampString(module.title !== undefined ? module.title : '', 60);
      if (moduleTitle.length === 0) {
        continue;
      }
      const fields: string[] = [`"kind":${JSON.stringify(kind)}`, `"title":${JSON.stringify(moduleTitle)}`];
      if (module.value !== undefined) {
        fields.push(`"value":${JSON.stringify(OverlayService.clampString(module.value, 500))}`);
      }
      if (module.unit !== undefined) {
        fields.push(`"unit":${JSON.stringify(OverlayService.clampString(module.unit, 20))}`);
      }
      const items = OverlayService.clampList(module.items, 8, 200);
      if (items.length > 0) {
        fields.push(`"items":${JSON.stringify(items)}`);
      }
      const columns = OverlayService.clampList(module.columns, 6, 40);
      if (columns.length > 0) {
        fields.push(`"columns":${JSON.stringify(columns)}`);
      }
      if (module.rows !== undefined && module.rows.length > 0) {
        const rows: string[][] = [];
        for (const row of module.rows.slice(0, 8)) {
          rows.push(OverlayService.clampList(row, 6, 80));
        }
        fields.push(`"rows":${JSON.stringify(rows)}`);
      }
      modules.push(`{${fields.join(',')}}`);
    }
    if (modules.length === 0) {
      return OverlayService.toolFailure('工作台模块缺少标题');
    }
    const workspace = `{"title":${JSON.stringify(title)},"subtitle":${JSON.stringify(subtitle)},"modules":[${modules.join(',')}]}`;
    return {
      ok: true,
      content: workspace,
      display: `工作台 · ${modules.length} 个模块`,
      workspace: workspace
    };
  }

  private static decodeOutput(data: Uint8Array): string {
    try {
      const decoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });
      return decoder.decodeWithStream(data, { stream: false });
    } catch (error) {
      return '';
    }
  }

  private static async toolExecuteCmd(rawCommand: string,
    ctx: common.Context | undefined): Promise<OverlayToolResult> {
    const command = rawCommand.trim().slice(0, 2000);
    if (command.length === 0) {
      return OverlayService.toolFailure('命令为空');
    }
    if (/[;&|><`$(){}\n]/.test(command)) {
      return OverlayService.toolFailure('禁止串联、重定向或子命令');
    }
    const head = command.split(/\s+/)[0];
    if (!SIDEBAR_SAFE_COMMANDS.includes(head)) {
      return OverlayService.toolFailure(
        `只允许只读命令（${SIDEBAR_SAFE_COMMANDS.join(' / ')}）`);
    }
    try {
      const child = process.runCmd(command, { timeout: 15000, maxBuffer: 256 * 1024 });
      const exitCode = await child.wait();
      const stdout = OverlayService.decodeOutput(await child.getOutput());
      const stderr = OverlayService.decodeOutput(await child.getErrorOutput());
      child.close();
      const result = `{"command":${JSON.stringify(command)},"exitCode":${exitCode},"stdout":${JSON.stringify(stdout.slice(0, 4000))},"stderr":${JSON.stringify(stderr.slice(0, 1500))}}`;
      const firstLine = (stdout.trim() || stderr.trim()).split('\n')[0].slice(0, 80);
      const display = `exit ${exitCode}${firstLine.length > 0 ? ` · ${firstLine}` : ' · 无输出'}`;
      return { ok: exitCode === 0, content: result, display: display };
    } catch (error) {
      const fallback = OverlayService.runBuiltinCommand(command, ctx);
      if (fallback !== undefined) {
        return fallback;
      }
      return OverlayService.toolFailure(
        `命令执行失败：${(error as BusinessError).message || '系统拒绝执行'}`);
    }
  }

  private static runBuiltinCommand(command: string, ctx?: common.Context): OverlayToolResult | undefined {
    const root = ctx !== undefined ? ctx.filesDir : '';
    const tokens = command.split(/\s+/);
    const verb = tokens[0].toLowerCase();
    if (verb === 'pwd') {
      return root.length > 0 ? { ok: true, content: root, display: root } : undefined;
    }
    if (verb === 'uname') {
      let version = '';
      let model = '';
      try {
        version = `${deviceInfo.osFullName}`;
        model = `${deviceInfo.productModel}`;
      } catch (error) {
      }
      if (version.length === 0 || version === 'undefined') {
        version = 'OpenHarmony 4.1';
      }
      const text = `${version}${model.length > 0 ? ` ${model}` : ''} x86_64`;
      return { ok: true, content: text, display: text };
    }
    if (verb === 'date') {
      const text = new Date().toString();
      return { ok: true, content: text, display: text };
    }
    if (root.length === 0) {
      return undefined;
    }
    if (verb === 'ls') {
      const target = tokens.length > 1
        ? OverlayService.normalizePath(tokens[1].startsWith('/') ? tokens[1] : `${root}/${tokens[1]}`)
        : root;
      if (target.length === 0 || (target !== root && !target.startsWith(`${root}/`))) {
        return OverlayService.toolFailure('路径越界');
      }
      try {
        const names = fs.listFileSync(target);
        const lines: string[] = [];
        for (const name of names.slice(0, 200)) {
          try {
            const stat = fs.statSync(`${target}/${name}`);
            lines.push(`${stat.isDirectory() ? 'd' : '-'} ${stat.size}\t${name}`);
          } catch (error) {
            lines.push(`? 0\t${name}`);
          }
        }
        const text = lines.join('\n') || '（空目录）';
        return { ok: true, content: text, display: `${target} · ${names.length} 项` };
      } catch (error) {
        return OverlayService.toolFailure(`无法列出目录：${target}`);
      }
    }
    if (verb === 'cat' && tokens.length > 1) {
      const target = OverlayService.normalizePath(
        tokens[1].startsWith('/') ? tokens[1] : `${root}/${tokens[1]}`);
      if (target.length === 0 || (target !== root && !target.startsWith(`${root}/`))) {
        return OverlayService.toolFailure('路径越界');
      }
      try {
        if (!fs.accessSync(target)) {
          return OverlayService.toolFailure(`无法读取文件：${target}`);
        }
        const text = fs.readTextSync(target);
        return { ok: true, content: text.slice(0, 16000), display: `${target} · ${text.length} 字符` };
      } catch (error) {
        return OverlayService.toolFailure(`无法读取文件：${target}`);
      }
    }
    return undefined;
  }

  private static normalizePath(path: string): string {
    const stack: string[] = [];
    for (const part of path.split('/')) {
      if (part.length === 0 || part === '.') {
        continue;
      }
      if (part === '..') {
        if (stack.length === 0) {
          return '';
        }
        stack.pop();
      } else {
        stack.push(part);
      }
    }
    return stack.length === 0 ? '/' : `/${stack.join('/')}`;
  }

  private static systemSummary(): string {
    try {
      const version = `${deviceInfo.osFullName}`;
      const model = `${deviceInfo.productModel}`;
      return `${version.length > 0 ? version : 'OpenHarmony 4.1'}${model.length > 0 ? ` · ${model}` : ''}`;
    } catch (error) {
      return 'OpenHarmony 4.1';
    }
  }

  private static toolReadWindow(info?: OverlayWindowInfo): OverlayToolResult {
    const mainApp = info !== undefined && info.mainApp.length > 0 ? info.mainApp : '未知';
    const scene = info !== undefined && info.scene.length > 0 ? info.scene : 'none';
    const sceneHint = info !== undefined ? info.sceneHint : '';
    const count = info !== undefined ? info.capsuleNotes : 0;
    const latest = info !== undefined ? info.latestCapsule : '';
    const snapshot =
      `{"mainApp":${JSON.stringify(mainApp)},"scene":${JSON.stringify(scene)},"sceneHint":${JSON.stringify(sceneHint)},"capsuleNotes":${count},"latestCapsule":${JSON.stringify(latest)},"system":${JSON.stringify(OverlayService.systemSummary())}}`;
    return {
      ok: true,
      content: snapshot,
      display: `主窗口 ${mainApp} · 场景 ${scene === 'none' ? '无' : scene} · 胶囊 ${count} 条`
    };
  }

  private static toolWriteFile(ctx: common.Context | undefined, rawPath: string,
    content: string, append: boolean): OverlayToolResult {
    if (ctx === undefined) {
      return OverlayService.toolFailure('窗口上下文不可用，无法解析工作区目录');
    }
    const path = rawPath.trim();
    if (path.length === 0) {
      return OverlayService.toolFailure('路径为空');
    }
    if (content.length > 200000) {
      return OverlayService.toolFailure('内容过大（上限 200KB）');
    }
    const root = ctx.filesDir;
    const resolved = OverlayService.normalizePath(path.startsWith('/') ? path : `${root}/${path}`);
    if (resolved.length === 0) {
      return OverlayService.toolFailure('路径包含越界片段');
    }
    if (resolved !== root && !resolved.startsWith(`${root}/`)) {
      return OverlayService.toolFailure(`只允许写入工作区 ${root} 内`);
    }
    const slash = resolved.lastIndexOf('/');
    const dir = slash > 0 ? resolved.slice(0, slash) : '';
    try {
      if (dir.length > 0 && !fs.accessSync(dir)) {
        fs.mkdirSync(dir, true);
      }
      const flags = fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE |
        (append ? fs.OpenMode.APPEND : fs.OpenMode.TRUNC);
      const file = fs.openSync(resolved, flags);
      fs.writeSync(file.fd, content);
      fs.closeSync(file);
      const size = fs.statSync(resolved).size;
      return {
        ok: true,
        content: `{"path":${JSON.stringify(resolved)},"bytes":${size},"append":${append}}`,
        display: `写入 ${resolved} · ${size} 字节`
      };
    } catch (error) {
      return OverlayService.toolFailure(
        `写入失败：${(error as BusinessError).message || resolved}`);
    }
  }

  static transcribeRoot(config: OverlayConfig): string {
    const local = stripSlash(config.transcribeBase);
    if (local.length > 0) {
      return OverlayService.apiRoot(local);
    }
    return OverlayService.apiRoot(config.baseUrl);
  }

  static readonly ASR_BINARY = '/system/bin/whisper-cli';
  static readonly ASR_MODEL = '/system/etc/whisper/ggml-large-v3-turbo-q5_0.bin';

  static localAsrReady(): boolean {
    try {
      return fs.accessSync(OverlayService.ASR_BINARY) && fs.accessSync(OverlayService.ASR_MODEL);
    } catch (error) {
      return false;
    }
  }

  private static async transcribeLocal(ctx: common.Context, filePath: string): Promise<string> {
    const output = `${ctx.filesDir}/asr_${Date.now()}`;
    const command = `${OverlayService.ASR_BINARY} -m ${OverlayService.ASR_MODEL} -f ${filePath} -l zh -otxt -of ${output} -nt -np`;
    const child = process.runCmd(command, { timeout: 300000, maxBuffer: 512 * 1024 });
    let exitCode = -1;
    try {
      exitCode = await child.wait();
      const stderr = OverlayService.decodeOutput(await child.getErrorOutput());
      if (exitCode !== 0) {
        throw new Error(stderr.trim().slice(0, 200) || `whisper 退出码 ${exitCode}`);
      }
    } finally {
      try {
        child.close();
      } catch (error) {
      }
    }
    const txt = `${output}.txt`;
    if (!fs.accessSync(txt)) {
      throw new Error('本地转写没有生成结果');
    }
    const text = fs.readTextSync(txt).trim();
    try {
      fs.unlinkSync(txt);
    } catch (error) {
    }
    return text;
  }

  static transcribe(config: OverlayConfig, filePath: string, ctx?: common.Context): Promise<string> {
    if (ctx !== undefined && OverlayService.localAsrReady()) {
      return OverlayService.transcribeLocal(ctx, filePath).catch((error: Error) => {
        const root = OverlayService.transcribeRoot(config);
        if (root === '/v1' || root.length === 0) {
          throw new Error(`本地转写失败：${error.message || '未知错误'}`);
        }
        return OverlayService.transcribeCloud(config, filePath);
      });
    }
    return OverlayService.transcribeCloud(config, filePath);
  }

  private static transcribeCloud(config: OverlayConfig, filePath: string): Promise<string> {
    const root = OverlayService.transcribeRoot(config);
    if (root === '/v1' || root.length === 0) {
      return Promise.resolve('');
    }
    const wav = filePath.toLowerCase().endsWith('.wav');
    const request = http.createHttp();
    return new Promise<string>((resolve, reject) => {
      const headers: Record<string, string> = {};
      if (config.apiKey.trim().length > 0) {
        headers['Authorization'] = `Bearer ${config.apiKey}`;
      }
      request.request(`${root}/audio/transcriptions`, {
        method: http.RequestMethod.POST,
        header: headers,
        multiFormDataList: [
          {
            name: 'file',
            contentType: wav ? 'audio/wav' : 'audio/m4a',
            remoteFileName: wav ? 'voice.wav' : 'voice.m4a',
            filePath: filePath
          },
          {
            name: 'model',
            contentType: 'text/plain',
            data: config.transcribeModel
          }
        ],
        expectDataType: http.HttpDataType.STRING
      }).then((response) => {
        if (response.responseCode < 200 || response.responseCode >= 300) {
          reject(new Error(`HTTP ${response.responseCode}`));
          return;
        }
        try {
          const raw = typeof response.result === 'string' ? response.result : JSON.stringify(response.result);
          const parsed = JSON.parse(raw) as TranscriptResult;
          resolve(parsed.text ? parsed.text.trim() : '');
        } catch (error) {
          reject(new Error('无法解析转写结果'));
        }
      }).catch((error: BusinessError) => {
        reject(new Error(error.message || '网络错误'));
      }).finally(() => {
        try {
          request.destroy();
        } catch (error) {
        }
      });
    });
  }

  static noteFile(ctx: common.Context): string {
    return `${ctx.filesDir}/${OVERLAY_NOTE_FILE}`;
  }

  static loadNotes(ctx: common.Context): OverlayNote[] {
    const notes: OverlayNote[] = [];
    try {
      const path = OverlayService.noteFile(ctx);
      if (!fs.accessSync(path)) {
        return notes;
      }
      const parsed = JSON.parse(fs.readTextSync(path)) as RawNote[];
      if (!Array.isArray(parsed)) {
        return notes;
      }
      for (const item of parsed) {
        if (item && typeof item.id === 'number' && typeof item.text === 'string') {
          notes.push({
            id: item.id,
            text: item.text,
            time: typeof item.createdAt === 'string' ? item.createdAt : '',
            done: item.done === true,
            important: item.important === true,
            category: typeof item.category === 'number' && item.category >= 0 && item.category <= 4
              ? Math.floor(item.category) : 0,
            audio: typeof item.audio === 'string' ? item.audio : '',
            tags: Array.isArray(item.tags) ? item.tags.filter((tag: string) => typeof tag === 'string').slice(0, 6) : undefined,
            aiTitle: typeof item.aiTitle === 'string' ? item.aiTitle : undefined,
            aiBrief: typeof item.aiBrief === 'string' ? item.aiBrief : undefined,
            polished: typeof item.polished === 'string' ? item.polished : undefined,
            todos: Array.isArray(item.todos) ? item.todos.filter((todo: string) => typeof todo === 'string').slice(0, 6) : undefined,
            scene: typeof item.scene === 'string' ? item.scene : undefined
          });
        }
      }
    } catch (error) {
      hilog.warn(0x0000, 'R3OVL', 'loadNotes failed: %{public}s',
        (error as BusinessError).message || 'unknown');
    }
    return notes.slice(0, 100);
  }

  static saveNotes(ctx: common.Context, notes: OverlayNote[]): void {
    try {
      const raw: RawNote[] = [];
      for (const note of notes) {
        raw.push({
          id: note.id,
          text: note.text,
          createdAt: note.time,
          done: note.done,
          important: note.important,
          category: note.category,
          audio: note.audio,
          tags: note.tags,
          aiTitle: note.aiTitle,
          aiBrief: note.aiBrief,
          polished: note.polished,
          todos: note.todos,
          scene: note.scene
        });
      }
      const file = fs.openSync(OverlayService.noteFile(ctx),
        fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(file.fd, JSON.stringify(raw));
      } finally {
        fs.closeSync(file);
      }
    } catch (error) {
      hilog.warn(0x0000, 'R3OVL', 'saveNotes file failed: %{public}s',
        (error as BusinessError).message || 'unknown');
    }
    OverlayService.mirrorNotesToStore(ctx, notes);
  }

  // The desktop keeps its own capsule list in preferences; mirror writes here
  // so notes recorded from a float survive a launcher restart.
  private static mirrorNotesToStore(ctx: common.Context, notes: OverlayNote[]): void {
    OverlayService.openStoreByName(ctx, 'duo_flash_capsules').then(async (store) => {
      const previous = (await store.get('capsule_count', 0)) as number;
      const count = typeof previous === 'number' ? previous : 0;
      for (let index = 0; index < notes.length; index++) {
        const note = notes[index];
        const raw: RawNote = {
          id: note.id,
          text: note.text,
          createdAt: note.time,
          done: note.done,
          important: note.important,
          category: note.category,
          audio: note.audio,
          tags: note.tags,
          aiTitle: note.aiTitle,
          aiBrief: note.aiBrief,
          polished: note.polished,
          todos: note.todos,
          scene: note.scene
        };
        await store.put(`capsule_${index}`, JSON.stringify(raw));
      }
      for (let index = notes.length; index < count; index++) {
        await store.delete(`capsule_${index}`);
      }
      await store.put('capsule_count', notes.length);
      await store.flush();
    }).catch((error: BusinessError) => {
      hilog.warn(0x0000, 'R3OVL', 'saveNotes store failed: %{public}s',
        error.message || 'unknown');
    });
  }

  private static openStoreByName(ctx: common.Context, name: string): Promise<preferences.Preferences> {
    return preferences.getPreferences(ctx, name);
  }

  static addNote(ctx: common.Context, text: string): OverlayNote | undefined {
    return OverlayService.addNoteWithAudio(ctx, text, '', 0);
  }

  static addNoteWithAudio(ctx: common.Context, text: string, audio: string,
    category: number = 0, ai?: OverlayInsight): OverlayNote | undefined {
    const trimmed = text.trim().slice(0, 1000);
    if (trimmed.length === 0) {
      return undefined;
    }
    const note: OverlayNote = {
      id: Date.now(),
      text: trimmed,
      time: new Date().toISOString(),
      done: false,
      important: false,
      category: category >= 0 && category <= 4 ? Math.floor(category) : 0,
      audio: audio
    };
    if (ai !== undefined) {
      note.tags = ai.tags.slice(0, 6);
      note.aiTitle = ai.title;
      note.aiBrief = ai.brief;
      note.polished = ai.polished;
      note.todos = ai.todos.slice(0, 6);
      note.scene = ai.scene;
    }
    const merged = [note].concat(OverlayService.loadNotes(ctx)).slice(0, 100);
    OverlayService.saveNotes(ctx, merged);
    return note;
  }
}

interface TranscriptResult {
  text?: string;
}

interface RawNote {
  id: number;
  text: string;
  createdAt: string;
  done: boolean;
  important: boolean;
  category?: number;
  audio?: string;
  tags?: string[];
  aiTitle?: string;
  aiBrief?: string;
  polished?: string;
  todos?: string[];
  scene?: string;
}