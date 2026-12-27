# The staff

32 people in 8 departments, one permanent employee for each role. The app keeps its own copy of these files in
`~/Library/Application Support/HQ`; you edit that copy in the Staff window (⇧⌘S), and the files here are only its start.

## Who works here

What they may do: **R** read; **D** write documents in HQ's scratch folder; **W** write in their own worktree; **T** run the
project's tools from an allowlist; **Web** read public pages. Nobody may publish, send, push or buy anything.

| Role | File name | May | Lead |
|---|---|---|---|
| **Leadership** | | | |
| CEO | `ceo` | R | Chief of staff |
| Chief of staff | `chief-of-staff` | R | CEO |
| **Product** | | | |
| Business analyst | `business-analyst` | D | Product manager |
| Product manager | `product-manager` | R, D | Product manager |
| UX researcher | `ux-researcher` | D, Web | Product manager |
| **Design** | | | |
| Brand designer | `brand-designer` | D, W | UI/UX designer |
| UI/UX designer | `ui-ux-designer` | R, D, W | UI/UX designer |
| **Engineering** | | | |
| Backend developer | `backend-developer` | W, T | Tech lead |
| DevOps engineer | `devops-engineer` | W, T | Tech lead |
| Frontend developer | `frontend-developer` | W, T | Tech lead |
| Mobile developer | `mobile-developer` | W, T | Tech lead |
| QA engineer | `qa-engineer` | R, T | Tech lead |
| Security engineer | `security-engineer` | R, T | Tech lead |
| Tech lead | `tech-lead` | R, W, T | Tech lead |
| Technical writer | `technical-writer` | D, W | Tech lead |
| **Data** | | | |
| Data analyst | `data-analyst` | D, T | Data engineer |
| Data engineer | `data-engineer` | W, T | Data engineer |
| ML engineer | `ml-engineer` | W, T | Data engineer |
| **Business** | | | |
| Financial analyst | `financial-analyst` | D | Strategy / business development |
| Market researcher | `market-researcher` | R, D, Web | Strategy / business development |
| Operations manager | `operations-manager` | D, Web | Strategy / business development |
| Strategy / business development | `strategy` | D, Web | Strategy / business development |
| **Marketing and sales** | | | |
| Content writer | `content-writer` | D | Marketing manager |
| Customer support | `customer-support` | D | Marketing manager |
| Marketing manager | `marketing-manager` | D, Web | Marketing manager |
| Sales representative | `sales-representative` | D | Marketing manager |
| SEO specialist | `seo-specialist` | D, Web | Marketing manager |
| Social media manager | `social-media-manager` | D | Marketing manager |
| **People and admin** | | | |
| Executive assistant | `executive-assistant` | D | HR / recruiter |
| HR / recruiter | `hr-recruiter` | D | HR / recruiter |
| Intern | `intern` | D, W | HR / recruiter |
| Legal assistant | `legal-assistant` | D | HR / recruiter |
## Role cards

`Staff/roles/<role>.md`: a short header, then the instructions the employee gets. The rules are in
`Packages/HQEngine/Schemas/role-card.schema.json`; HQ checks a card before saving it and names each field that is wrong.

| Field | Meaning |
|---|---|
| `permissions` | the letters above. The strictest rule always wins, so a card can't give more than HQ allows |
| `lead` | who reviews their work and scores their exercises |
| `brain`, `model` | the CLI and the usual model size. The router may choose another size per run (Settings → Models) |
| `phases` | the kinds of task the CEO may give them |
| `skills` | gstack skills they work by |
| `accessory` | what tells them apart in the office |

A look (person or robot), a name and a level are not on the card. They change nothing about the work.

The handbook (`Company/handbook.md`; Settings → Handbook) goes to everyone.

## Adding a role

1. Write `Staff/roles/<role>.md` with every field above, and three exercises in `Staff/drills/<role>/`.
2. Add the role to `Roster` in HQBuilding, with its department, and give it a look as a person and as a robot
   (`DESIGN.md` lists all 32; `Art/blender` makes them).
3. Run the engine and scene tests. They fail while a role lacks a card, a look, a desk or its exercises.

## Exercises (drills)

`Staff/drills/<role>/*.md`, three or more per role. Each has three parts:

- **Task:** what to do, in a sentence or two.
- **Fixture:** everything needed to do it. An exercise never reads your files.
- **Rubric:** what earns points, adding up to 10. The department's lead scores by it.

The mean of the last five scores is the level: below 6 Junior, from 6 Mid, from 8 Senior; "New" before three exercises. The CEO
gives the hardest tasks to the highest scorer of a role.

`Staff/drills/sources.yml` lists which roles use a tool and the official sites its news may be read from at night. HQ opens
nothing else in training.

## Training

Everyone trains every 15 days, in the night shift only, on at most 10% of the week's usage. The night shift is off until you
turn it on in Settings. Changes to permissions or safety rules wait for you in Monday's report; the CEO answers changes to
wording and skills, and you can overturn each one.
