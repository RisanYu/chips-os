// SPDX-License-Identifier: Apache-2.0
// Local-first understanding core for Revolution III.
// Cloud LLMs are optional; every function here works offline and deterministically.

export interface AiAppRef {
  names: string[];
  key: string;
}

export interface CommandStep {
  id: number;
  kind: string; // open | close | note | scene | tile | screenshot | compress | move | unknown
  label: string;
  target: string;
  done: boolean;
  skipped: boolean;
}

export interface CapsuleInsight {
  category: number;
  tags: string[];
  todos: string[];
  title: string;
  brief: string;
  polished: string;
}

interface TagRule {
  tag: string;
  pattern: string;
}

export class TntAiCore {
  static readonly CATEGORY_NAMES: string[] = ['记事', '重要事项', '待办', '待发送', '灵感'];

  private static tagRules(): TagRule[] {
    return [
      { tag: '开发', pattern: '代码|编译|构建|接口|报错|bug|函数|服务器|部署|仓库|commit|分支' },
      { tag: '设计', pattern: '设计|版式|配色|视觉|交互|图标|海报|ui|ux|字体' },
      { tag: '素材', pattern: '素材|图片|截图|视频|音频|字体|壁纸|图标包' },
      { tag: '会议', pattern: '会议|讨论|沟通|汇报|对齐|评审|面谈' },
      { tag: '工作', pattern: '工作|项目|需求|客户|上线|排期|文档|方案' },
      { tag: '购物', pattern: '买|购|下单|快递|到货|价格|预算' },
      { tag: '学习', pattern: '学习|课程|书|论文|笔记|复习|考试' },
      { tag: '健康', pattern: '健身|跑步|睡眠|医院|体检|吃药|运动' },
      { tag: '生活', pattern: '家里|水电|房租|快递|周末|旅行|做饭' },
      { tag: '发布', pattern: '发布|推送|公众号|微博|小红书|视频号' }
    ];
  }

  private static apps(): AiAppRef[] {
    return [
      { names: ['文件管理器', '文件', '文件夹', 'files'], key: 'files' },
      { names: ['相册', '图库', '照片', 'gallery'], key: 'gallery' },
      { names: ['便签', '备忘录', '笔记', 'notes'], key: 'notes' },
      { names: ['浏览器', '网页', 'browser'], key: 'browser' },
      { names: ['计算器', 'calc'], key: 'calculator' },
      { names: ['音乐', '播放器', 'music'], key: 'music' },
      { names: ['时钟', '闹钟', 'clock'], key: 'clock' },
      { names: ['天气', 'weather'], key: 'weather' },
      { names: ['日历', 'calendar'], key: 'calendar' },
      { names: ['录音机', '录音', 'recorder'], key: 'recorder' },
      { names: ['邮件', '邮箱', 'mail'], key: 'mail' },
      { names: ['短信', '信息', 'mms'], key: 'mms' },
      { names: ['通讯录', '联系人', 'contacts'], key: 'contacts' },
      { names: ['相机', '拍照', 'camera'], key: 'camera' },
      { names: ['视频', 'video'], key: 'video' },
      { names: ['设置', 'settings'], key: 'settings' },
      { names: ['应用商店', '商店', 'store'], key: 'store' },
      { names: ['ai', 'AI助手', '助手'], key: 'ai' }
    ];
  }

  static findApp(text: string): string {
    const lowered = text.toLowerCase();
    const table = TntAiCore.apps();
    for (let index = 0; index < table.length; index++) {
      const ref = table[index];
      for (let nameIndex = 0; nameIndex < ref.names.length; nameIndex++) {
        if (lowered.indexOf(ref.names[nameIndex].toLowerCase()) >= 0) {
          return ref.key;
        }
      }
    }
    return '';
  }

  static classify(text: string): number {
    const value = text.toLowerCase();
    if (/发给|发送|转给|告诉|回复|转发|邮件|告诉一下/.test(value)) {
      return 3;
    }
    if (/重要|紧急|必须|务必|关键|立刻|马上|千万别| Deadline|deadline/.test(value)) {
      return 1;
    }
    if (/记得|待办|要做|需要|安排|提醒|完成|提交|明天|后天|下周|周[一二三四五六日]|[0-9]+点|截止/.test(value)) {
      return 2;
    }
    if (/灵感|想法|点子|创意|设计|概念|方案|也许|或许|如果.*就/.test(value)) {
      return 4;
    }
    return 0;
  }

  static tagList(text: string): string[] {
    const tags: string[] = [];
    const rules = TntAiCore.tagRules();
    for (let index = 0; index < rules.length && tags.length < 4; index++) {
      if (new RegExp(rules[index].pattern, 'i').test(text)) {
        tags.push(rules[index].tag);
      }
    }
    const hash = text.match(/#[^\s#，。；、]{1,8}/g);
    if (hash !== null) {
      for (let index = 0; index < hash.length && tags.length < 4; index++) {
        const tag = hash[index].slice(1);
        if (tags.indexOf(tag) < 0) {
          tags.push(tag);
        }
      }
    }
    if (tags.length === 0) {
      tags.push('闪念');
    }
    return tags;
  }

  static todoList(text: string): string[] {
    const todos: string[] = [];
    const clauses = text.split(/[。！？!?；;\n]+/);
    for (let index = 0; index < clauses.length && todos.length < 4; index++) {
      const parts = clauses[index].split(/[，,、]+/);
      for (let partIndex = 0; partIndex < parts.length && todos.length < 4; partIndex++) {
        let clause = parts[partIndex].trim();
        if (clause.length === 0 || !/要|需要|记得|安排|完成|发|联系|准备|整理|写|做|买|开|检查|提交|回复|跟进|确认/.test(clause)) {
          continue;
        }
        clause = clause.replace(/^(然后|接着|所以|那个|还有|以及|顺便|另外|对了|记得|要|需要|请|帮我|先|再)+/, '').trim();
        clause = clause.replace(/[。！!？?]+$/, '').trim();
        if (clause.length >= 2 && todos.indexOf(clause) < 0) {
          todos.push(clause.length > 42 ? `${clause.slice(0, 42)}…` : clause);
        }
      }
    }
    return todos;
  }

  static polish(text: string): string {
    let value = text.replace(/[嗯呃啊额]+[，,、]?/g, '');
    value = value.replace(/那个|就是说|然后就是|这个这个/g, '');
    value = value.replace(/\s+/g, ' ').trim();
    const parts = value.split(/[。！？!?]/);
    const sentences: string[] = [];
    for (let index = 0; index < parts.length; index++) {
      const part = parts[index].trim();
      if (part.length === 0) {
        continue;
      }
      sentences.push(`${part}。`);
    }
    return sentences.length > 0 ? sentences.join('') : value;
  }

  static titleOf(text: string): string {
    const cleaned = text.replace(/^[嗯呃啊额，,、\s]+/, '').trim();
    const first = cleaned.split(/[。！？!?；;\n，,]/)[0].trim();
    const value = first.length > 0 ? first : cleaned;
    return value.length > 18 ? `${value.slice(0, 18)}…` : value;
  }

  static briefOf(text: string): string {
    const title = TntAiCore.titleOf(text);
    return text.length > title.length + 1 ? title : text;
  }

  static insight(text: string): CapsuleInsight {
    return {
      category: TntAiCore.classify(text),
      tags: TntAiCore.tagList(text),
      todos: TntAiCore.todoList(text),
      title: TntAiCore.titleOf(text),
      brief: TntAiCore.briefOf(text),
      polished: TntAiCore.polish(text)
    };
  }

  static draft(text: string, title: string): string {
    const insight = TntAiCore.insight(text);
    const lines: string[] = [];
    lines.push(`# ${title.trim().length > 0 ? title.trim() : insight.title}`);
    lines.push('');
    lines.push('## 背景');
    lines.push(insight.polished);
    lines.push('');
    lines.push('## 要点');
    for (let index = 0; index < insight.tags.length; index++) {
      lines.push(`- 方向：${insight.tags[index]}`);
    }
    if (insight.todos.length === 0) {
      lines.push('- 下一步：补充目标、范围与验收标准');
    } else {
      for (let index = 0; index < insight.todos.length; index++) {
        lines.push(`- 待办：${insight.todos[index]}`);
      }
    }
    lines.push('');
    lines.push('## 下一步');
    lines.push('- 确认目标与交付物');
    lines.push('- 拆分执行步骤与时间点');
    lines.push('');
    lines.push('> 由 Revolution III 闪念胶囊本地整理生成，可继续在对话框里扩写。');
    return lines.join('\n');
  }

  private static sceneOf(clause: string): string {
    if (/编码|写代码|开发场景|编程/.test(clause)) {
      return 'code';
    }
    if (/设计|素材|作图/.test(clause)) {
      return 'design';
    }
    if (/写作|文档|撰稿/.test(clause)) {
      return 'write';
    }
    return '';
  }

  private static noteTargetOf(clause: string): string {
    if (/闪念|胶囊/.test(clause)) {
      return 'capsule';
    }
    if (/便签|笔记|备忘录/.test(clause)) {
      return 'notes';
    }
    return '';
  }

  private static noteTextOf(clause: string): string {
    const colon = clause.split(/[：:]/);
    if (colon.length > 1) {
      return colon.slice(1).join('：').trim();
    }
    const stripped = clause
      .replace(/^(然后|接着|再|最后|还有|以及|顺便|另外)+/, '')
      .replace(/^(帮我|请|你)?(发|记|写|存|添加|新建)(一)?(条|个|下)?/, '')
      .replace(/(到|进|在)(便签|笔记|备忘录|闪念胶囊|胶囊|闪念)/g, '')
      .trim();
    return stripped;
  }

  static parseCommand(text: string): CommandStep[] {
    const steps: CommandStep[] = [];
    if (text.trim().length === 0) {
      return steps;
    }
    let seq = 1;
    const clauses = text.split(/[，,；;。]|然后|接着/);
    for (let index = 0; index < clauses.length; index++) {
      const clause = clauses[index].trim();
      if (clause.length === 0) {
        continue;
      }
      if (/关闭|关掉|退出/.test(clause)) {
        const app = TntAiCore.findApp(clause.replace(/关闭|关掉|退出/g, ''));
        if (app.length > 0) {
          steps.push({ id: seq++, kind: 'close', label: `关闭${TntAiCore.appLabel(app)}`, target: app, done: false, skipped: false });
          continue;
        }
      }
      if (/并排|铺开|分屏|左右|双窗/.test(clause)) {
        steps.push({ id: seq++, kind: 'tile', label: `铺开窗口：${clause}`, target: clause, done: false, skipped: false });
        continue;
      }
      const target = TntAiCore.noteTargetOf(clause);
      if (target.length > 0 && /发|记|写|存|添加|新建|便签|胶囊|笔记/.test(clause)) {
        const noteText = TntAiCore.noteTextOf(clause);
        steps.push({
          id: seq++, kind: 'note',
          label: `收进${target === 'capsule' ? '闪念胶囊' : '便签'}${noteText.length > 0 ? '：' + noteText : ''}`,
          target: `${target}\u0001${noteText}`, done: false, skipped: false
        });
        continue;
      }
      const scene = TntAiCore.sceneOf(clause);
      if (scene.length > 0 && /进入|切换|打开|场景|模式/.test(clause)) {
        steps.push({ id: seq++, kind: 'scene', label: `切换${scene === 'code' ? '编码' : (scene === 'design' ? '设计' : '写作')}场景`, target: scene, done: false, skipped: false });
        continue;
      }
      if (/打开|启动|进入/.test(clause)) {
        const app = TntAiCore.findApp(clause);
        if (app.length > 0) {
          steps.push({ id: seq++, kind: 'open', label: `打开${TntAiCore.appLabel(app)}`, target: app, done: false, skipped: false });
          continue;
        }
      }
      if (/压缩/.test(clause)) {
        steps.push({ id: seq++, kind: 'compress', label: '压缩图片', target: clause, done: false, skipped: false });
        continue;
      }
      if (/截图|截屏/.test(clause)) {
        steps.push({ id: seq++, kind: 'screenshot', label: '查找/截取屏幕图片', target: clause, done: false, skipped: false });
        continue;
      }
      if (/存到|移动到|挪到|放到/.test(clause)) {
        steps.push({ id: seq++, kind: 'move', label: `移动文件：${clause}`, target: clause, done: false, skipped: false });
      }
    }
    return steps;
  }

  static appLabel(key: string): string {
    if (key === 'files') { return '文件管理器'; }
    if (key === 'gallery') { return '相册'; }
    if (key === 'notes') { return '便签'; }
    if (key === 'browser') { return '浏览器'; }
    if (key === 'calculator') { return '计算器'; }
    if (key === 'music') { return '音乐'; }
    if (key === 'clock') { return '时钟'; }
    if (key === 'weather') { return '天气'; }
    if (key === 'calendar') { return '日历'; }
    if (key === 'recorder') { return '录音机'; }
    if (key === 'mail') { return '邮件'; }
    if (key === 'mms') { return '短信'; }
    if (key === 'contacts') { return '通讯录'; }
    if (key === 'camera') { return '相机'; }
    if (key === 'video') { return '视频'; }
    if (key === 'settings') { return '设置'; }
    if (key === 'store') { return '应用商店'; }
    if (key === 'ai') { return 'AI 助手'; }
    return key;
  }
}