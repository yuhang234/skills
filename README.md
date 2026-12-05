# Agent Skills

这是 yuhang234 的个人 Agent Skill 汇总仓库（Skill Hub），用于集中保存和索引本人编写的独立 Skill。

## 汇总规则

- 只收录本人专门创建、以 Skill 为主要交付物的独立仓库。
- 保留每个来源仓库的目录结构和文件内容，包括 `SKILL.md`、README、references、scripts、配置、测试及许可证等。
- 普通软件项目中附带的 `.agents/skills/`、`.claude/skills/`、内置 Skill、插件示例和第三方仓库内容不在本仓库汇总范围内。
- 本仓库中的副本是汇总时的快照；源仓库仍然是各自项目的独立维护位置，修改源仓库后不会自动同步到这里。

## Skills

### 1. university-hardware-course-research

- **目录：** [university-hardware-course-research](./university-hardware-course-research/)
- **主文件：** [SKILL.md](./university-hardware-course-research/SKILL.md)
- **用途：** 通用高校硬件课程实验调研。每次由用户指定学校、校区和课程方向，调研课程开设、教学大纲、实验项目、真实操作步骤和实验仪器图片，最终整理为一份完整 Word 文档。
- **默认课程方向：** 模拟电子、数字电子、单片机、嵌入式；用户可以指定增加或替换其他硬件课程。

### 2. ResearchKit

- **汇总目录：** [ResearchKit](./ResearchKit/)
- **主文件：** [SKILL.md](./ResearchKit/SKILL.md)
- **来源仓库：** [yuhang234/ResearchKit](https://github.com/yuhang234/ResearchKit)
- **用途：** 终端聚合调研路由器，编排网页搜索、B站、NotebookLM、社区、学术与代码检索等工具，生成可追溯的 Markdown 调研报告。
- **保留内容：** README、LICENSE、配置模板、references、安装脚本、探活和报告生成脚本、CI 工作流。

### 3. agent-orchestrator

- **汇总目录：** [agent-orchestrator](./agent-orchestrator/)
- **主文件：** [SKILL.md](./agent-orchestrator/SKILL.md)
- **来源仓库：** [yuhang234/agent-orchestrator](https://github.com/yuhang234/agent-orchestrator)
- **用途：** Herdr 环境下的多 Agent 协调 Skill，负责任务规划、子 Agent 提示词、CLI 启动、交付验证、过程监督和结果汇报。
- **保留内容：** README、references（Agent 启动矩阵、Herdr 命令、子 Agent 提示词模板、任务台账）及仓库配置文件。

### 4. Caption

- **汇总目录：** [captainskill](./captainskill/)
- **Skill 主文件：** [skills/caption/SKILL.md](./captainskill/skills/caption/SKILL.md)
- **来源仓库：** [yuhang234/captainskill](https://github.com/yuhang234/captainskill)
- **用途：** 面向 Windows 原生 Herdr 的单监督者、多 Agent 工作流 Skill。用户只与 Caption 对话，由 Caption 规划、调度、监督和验收 Worker。
- **保留内容：** 安装脚本、README、Skill、配置模板、references、PowerShell 脚本及测试。

## 使用方式

进入对应 Skill 目录，阅读其 `SKILL.md` 和 README，按照各 Skill 自身的安装与调用说明使用。不同 Skill 的运行环境和依赖可能不同，请以各自文档为准。

## 来源与维护

汇总时保留各独立来源仓库的原始文件内容和相对目录结构。若要修改某个 Skill 的正式版本，优先在其来源仓库维护，再按需更新本仓库中的副本。
