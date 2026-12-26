# 期刊与特刊数据说明

本次内置快照于 2026 年 12 月 26 日核对。目录、征稿通知、期刊资料分别维护。刷新特刊只检查下列四个公开来源。

## 特刊截稿日

| 期刊 | 自动检查的页面 | 如何确认日期 |
| --- | --- | --- |
| [IEEE JSAC](https://www.comsoc.org/publications/journals/ieee-jsac/cfp) | Special Issue 表格与征稿原文 | 核对全文投稿截止日，排除出版时间 |
| [IEEE TNSM](https://www.comsoc.org/publications/journals/ieee-tnsm/cfp) | 同上 | 官网明确标为 Closed 时保留关闭状态 |
| [软件学报](https://www.jos.org.cn/jos/news/list?category_id=zkzw) | 专刊征文最近 20 条和通知正文 | 对照标题与正文的截稿日期，忽略删除线旧日期、初审与修改稿日期 |
| [IEEE Internet of Things Journal](https://ieee-iotj.org/special-issues/) | Upcoming Special Issues 与 Closed Special Issues | 自动更新仅读取列表中的 Submission Deadline，识别 Extended to。内置 16 条已逐份对照原始 PDF，后续刷新不解析 PDF |

内置 56 条开放征稿，其中 18 条可自动更新。另 38 条依据 [IEEE Computer Society](https://www.computer.org/publications/author-resources/calls-for-papers) 和 [ScienceDirect](https://www.sciencedirect.com/browse/calls-for-papers?subject=computer-science) 的专题通知人工核实，随目录快照更新。每条记录保留独立原文链接。刊物可能限定专题范围、邀请对象或投稿资格，提交前请查看原文。

日期精确到日，未推断具体时刻或时区。再次核实改期时保留前一次日期。列表与公告冲突或条目消失时，保留旧记录并标记待核对。网络中断时继续使用上次成功的记录和时间。自动抓取仅覆盖公开页面能识别的条目。

## 期刊资料和指标

`windows/assets/journal-links.json` 中的 164 条记录按目录 ID 关联，跨领域收录的同刊可能出现多次。投稿链接可指向投稿系统或期刊官方投稿指南。指标的 `year` 指统计年度，`as_of` 表示资料日期。空白年度表示来源未明示，不能用抓取年份代替。

| 来源 | 收录内容 |
| --- | --- |
| [IEEE 期刊表，2026 年 12 月 1 日](https://open.ieee.org/wp-content/uploads/IEEE-Title-List-December-2026-CAPES.pdf) | 2025 年期刊影响因子、JCR 分区和 CiteScore。原刊名指标按表末脚注标注。JCR 分区与中科院分区是不同体系 |
| [ScienceDirect 计算机科学征稿目录](https://www.sciencedirect.com/browse/calls-for-papers?subject=computer-science) | 2026 年 12 月 26 日页面展示的影响因子和 CiteScore，未注明年度。征稿关闭后页面可能变化 |
| [ACM 影响因子公告，2025 年 7 月 2 日](https://www.acm.org/binaries/content/assets/press-releases/2025/july/news-release_impact_factors_2025_final.pdf) | 公告明确给出的影响因子，保留公告来源，未填统计年度 |

资料随版本维护，刷新特刊不会更新上述数值。未核实的数据留空。

## CCF 目录

- [国际第七版](https://www.ccf.org.cn/Academic_Evaluation/By_category/2026-03-31/870181.shtml)采用 2026 年 4 月 9 日勘误后的 PDF，295 条分类记录覆盖 291 种期刊。运行 `python3 scripts/update_journals.py 下载的目录.pdf` 重建，需要 `pdfplumber==0.11.9`。
- [国内 2025 版](https://www.ccf.org.cn/ccftjgjxskwml/2025-04-16/841096.shtml)采用 4 月 16 日正式发布的 68 种期刊，保留主办单位、刊号与语种。运行 `python3 scripts/update_domestic_journals.py 保存的正式页面.html` 重建。

两套目录存在交集，合计 363 条目录记录。目录维护依赖仅用于生成快照，使用应用无须安装 Python。
