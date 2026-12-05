# Agent Skills

这是 yuhang234 的个人 Agent Skill 仓库。

## Skills

### university-hardware-course-research

- **目录：** [university-hardware-course-research](./university-hardware-course-research/)
- **主文件：** [SKILL.md](./university-hardware-course-research/SKILL.md)
- **任务参数模板：** [任务参数模板.md](./university-hardware-course-research/templates/任务参数模板.md)
- **Word 报告结构模板：** [Word报告结构模板.md](./university-hardware-course-research/templates/Word报告结构模板.md)
- **用途：** 通用高校硬件课程实验调研。每次由用户指定学校、校区和课程方向，调研课程开设、教学大纲、实验项目、真实操作步骤和实验仪器图片，最终整理为一份完整 Word 文档。
- **默认课程方向：** 模拟电子、数字电子、单片机、嵌入式；用户可以指定增加或替换其他硬件课程。
- **核心要求：** 保留用户原始要求；学校信息不写死；优先核验目标学校官方资料；实验步骤必须区分官方内容、第三方补充和“根据原理整理”；图片数量按用户指定的上一版实际基数至少扩大到3倍；最终只交付一个 Word 文档，不单独制作 Excel。

## 调用示例

> 使用 university-hardware-course-research Skill，调研【目标学校】【指定校区或调研范围】的模电、数电、单片机、嵌入式等硬件课程，按照 Skill 中的全部要求深入查找课程开设情况、教学大纲、具体实验内容和实际操作步骤，扩充实验仪器图片，最后整理成一个完整的 Word 文档。

调用时必须由用户指定目标学校。不得默认使用上一次调研的学校，也不得把任何学校专属课程名称、网址、校区或设备信息写死为通用规则。
