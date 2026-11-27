# Testing the opening skeleton

The playtest asks whether a longer attack warning helps players clear the opening encounter and understand their defeats. The standard skeleton winds up for 24 simulation ticks (0.4 s). The gentler version takes 36 ticks (0.6 s). This change applies only to the opening skeleton. Both variants use the same route generator and later combat rules. A player can clear the opening by defeating the skeleton or making it past alive.

## Collecting a report

1. Enable the optional playtest on the title screen before starting a run. The game randomly assigns one variant per enrollment and remembers it across launches, new routes, and retries. Players outside the playtest get the standard opener.
2. Play normally. The results screen asks whether the cause of defeat was clear. Players can skip the question. Retrying the same route allows practice, and starting a new route samples a fresh seed.
3. Use the title screen's export control to share a cumulative JSON snapshot. To measure day-seven return, collect follow-up exports on UTC day eight or later. Arrange follow-up independently of whether the participant played again. A participant can open the title screen to export without recording a gameplay return.
4. Turning the playtest off erases its local counts and random participant ID. Re-enrolling creates a fresh ID and assignment. The game sends no automatic reports. Handing someone an exported report gives them a copy.

The report includes one random identifier to deduplicate repeated exports. It contains no names, accounts, device identifiers, absolute dates, individual run histories, or seeds. In a study, keep the latest export per enrollment and document missing follow-ups. People who choose to export can differ from people who do not. Volunteered reports alone cannot estimate retention for the full player population.

## Outcomes

Compare assigned groups at the participant level. Use the first enrolled run for the primary outcome so players who retry many times cannot dominate the comparison.

| Question | Export fields and calculation |
| --- | --- |
| Do players get past the opener? | Among participants with at least one run, compare the proportion with `firstRun.clearedOpening`. Also report `firstRun.reachedOpening` and the clearance rate among those who reached it. `counts.firstEncountersStarted` and `counts.firstEncountersCleared` describe subsequent practice together with first runs. |
| Do players voluntarily try again? | Among participants with at least one run, compare `firstRun.immediatelyReplayed`. This records starting a second run directly from the first results screen. For all runs, `counts.immediateReplays` counts taps into another run from results, including retries on a new seed. `counts.runsStarted` includes returning via the title screen. |
| Was the cause of defeat clear? | For each group, report yes, no, and skipped. Clear responses are `counts.understoodDefeats`, unclear responses are `counts.unclearDefeats`, and skipped responses are `counts.defeats` minus these two values. This is self-reported understanding. |
| Do players come back on day seven? | Day zero is the UTC date of the first enrolled run. Starting a run or actively resuming a backgrounded run on UTC day seven sets `returnedOnDay7`. Compare the proportion returning among reports with `day7WindowComplete`, which becomes true on day eight. List the number of players without a mature export separately. |

Before recruiting, choose a practically meaningful improvement in first-run clearance and size the study for that effect. Compare participant proportions with uncertainty intervals and inspect failure explanations from live playtests. Treat replay, day-seven return, and the optional survey as secondary measures. These fields cannot identify clinical addiction or establish why someone returned.

## Design evidence

- Across four video-game studies, perceived competence and autonomy were associated with enjoyment and preferences for future play. KnightScroll gives players a choice between fighting and bypassing the opener, plus an option to retry the same route. [Ryan, Rigby and Przybylski, 2006](https://doi.org/10.1007/s11031-006-9051-8)
- A meta-analysis of 28 studies across several settings found a moderate association between challenge–skill balance and flow. A randomized field experiment in one mobile puzzle game also found that easing difficulty increased longer-term retention among eligible established players. The signaling change here tests a new hypothesis in a different genre. [Fong, Zaleski and Leach, 2015](https://doi.org/10.1080/17439760.2014.967799) · [Ascarza, Netzer and Runge, 2025](https://www.sciencedirect.com/science/article/pii/S0167811625000060)
