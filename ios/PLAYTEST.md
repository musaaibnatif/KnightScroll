# KnightScroll playtests

> This document describes the legacy QA build. New enrollment is disabled in ordinary launches. Use the Debug launch argument `-ui-test-classic` for the research controls. Existing participants retain access to their report and withdrawal.

## Greywatch studies

Normal play needs no enrollment. **Settings** offers two separate opt-in studies alongside the original ones. A participant can join only one at a time. No study requests ads. Leaving a study erases its data while preserving earned rewards. The local JSON export uses an anonymous random enrollment identifier. It includes counts and window flags, with no calendar timestamps or device identifiers.

| Study | Assignment | Eligibility |
| --- | --- | --- |
| First repair | Player chooses the first crossing, or the game assigns a bridge or ferry at random and completes it on the first eligible homecoming. | Enroll before the first march. |
| Armory | Standard duplicate-free collection, or a free pick on every opening. | Enroll before opening any seals. |

Use separate groups. Keep the same difficulty, supply costs and seal schedule in both arms. Record the actual mix of first crossings. The assigned arm randomly allocates the crossing, while player choices may be imbalanced. Report that imbalance. The first-repair comparison includes the effect of the chosen route as well as the act of choosing.

Compare the share of all assigned participants who start a second march in the first 24 hours after enrollment. Include players who never start. Use a common follow-up window and wait for `first24HoursComplete`. Day seven uses the first run’s UTC date as day zero. Compare foreground menu seconds, exits before 70 m, voluntary exits at 70–119 m, defeats before 70 m and seals opened. The recorder counts explicit ends. An interrupted march may have a start with no end. A practice drill is excluded.

Before expanding the first repair, observe ten new players without coaching. Ask what changed and have each player use the new crossing. The proposed usability target is eight successful unaided attempts. Simulator and automated test results do not measure this outcome.

## Original road studies

These enrollments temporarily use the original flat road and pause kingdom progress. Run the studies in sequence with separate groups of participants. Invite each group to select its study in Settings before playing. Within each study the app randomly assigns a variant with equal probability. Assignment stays with an enrollment across runs, retries and launches. A player outside these two original studies gets Greywatch. There is no automatic enrollment or transmission.

| Study | Comparison | Held constant |
| --- | --- | --- |
| 1. Encounter order (`routeOrder`) | Fixed order versus a seeded shuffle of eligible fights within the same difficulty band. | Both groups get the same introduction, encounter catalog and difficulty rules, with recovery sections in the same places. Both use personal bests without the optional feat. |
| 2. Run feat (`feat`) | Personal bests alone versus personal bests plus one optional feat. | Both groups get varied encounter order and the same enemies, combat rules and personal-best scoring. |

The opening duel precedes the route-order manipulation. Its results help detect early quitting or unexpected differences between the groups. A run can end before the player reaches a shuffled fight. Recruit players for the second study separately so prior exposure to a different feature does not affect the comparison.

## Read the export

In Settings, the player can prepare and share the cumulative JSON report or leave the study to erase local study data. The random `participantID` deduplicates exports within an enrollment. Reports include counts, assignment and days since the first enrolled run. They omit account and device identifiers, calendar dates, free text and individual play histories. Leaving and rejoining starts fresh. Players who previously joined the opening-attack playtest can share or erase its archived version 1 report separately. Its observation window ends when the new recorder first opens it.

| Outcome | Measurement |
| --- | --- |
| Day-seven return | Day zero is the UTC date of the first enrolled run. Starting a run or actively resuming a backgrounded run on UTC day seven sets `returnedOnDay7`. Opening Settings to export does not count. Use `day7WindowComplete` to include participants only once the entire seventh UTC day has elapsed. |
| Voluntary second run | `startedSecondRun` counts a second run through any entry point, including on a later day. `firstRun.immediatelyReplayed` measures a second run started directly from the first results screen. `counts.immediateReplays` covers all results-screen replays. Compare snapshots from a common follow-up day. |
| Opening duel | `firstRun.reachedFirstDuel` marks an approach. `firstRun.firstDuelOutcome` is `kill` or `bypass`, and is absent for an unresolved duel. Report all three outcomes among those who reached the duel, plus the share who never reached it. `counts.firstDuelsReached`, `firstDuelKills` and `firstDuelBypasses` also cover repeat runs. |
| Frustration and defeat clarity | Optional ratings range from 1 (least frustrated) to 5 (most). `counts.frustrationRatings` gives five frequencies in that order. `counts.understoodDefeats` and `counts.unclearDefeats` describe a separate optional question. Also report `counts.defeats` and response counts so skipped ratings remain visible. |

Choose a minimum meaningful day-seven difference, recruitment target and analysis window before enrollment. Collect a follow-up from both groups on day eight, including people who stopped playing. Keep the latest export per enrollment at that window. Compare the fraction returning in each assigned group and report the difference in percentage points with a confidence interval. Analyze the voluntary second-run and duel measures alongside the primary result. For frustration, check the distribution and response coverage before choosing a variant. Report missing follow-ups separately. These local exports cannot observe somebody who declines to return a report, and replay counts alone cannot establish enjoyment or an effect on the wider audience.

## Design evidence

- A 32-person randomized evaluation in the endless mode of *Smash Time* found more rounds played with a generator that varied challenges and accounted for performance. KnightScroll tests encounter order separately from difficulty so the playtest can distinguish their effects. [Catarino and Martinho, 2019](https://ieee-cog.org/2020/papers2019/paper_49.pdf)
- A 40-player mobile-game experiment found that a tutorial improved novices’ reported flow. KnightScroll gives a first-duel hint when a swing can connect and lets experienced players move straight through. The study measured continued-use intentions. KnightScroll measures subsequent play. [Passalacqua and colleagues, 2020](https://doi.org/10.3390/mti4030041)

- A 28-study meta-analysis found a moderate relationship between challenge–skill balance and flow. A randomized field trial in one mobile puzzle game found that easing difficulty could change retention. These findings motivate holding challenge constant while testing encounter order. [Fong, Zaleski and Leach, 2015](https://doi.org/10.1080/17439760.2014.967799) · [Ascarza, Netzer and Runge, 2025](https://www.sciencedirect.com/science/article/pii/S0167811625000060)
- Across four game studies, perceived competence and autonomy were associated with enjoyment and preference for future play. Field experiments in two casual games also showed that optional objectives can reduce retention for some players. Give the feat a fair comparison against personal bests alone and check frustration alongside return. [Ryan, Rigby and Przybylski, 2006](https://doi.org/10.1007/s11031-006-9051-8) · [Andersen and colleagues, 2011](https://grail.cs.washington.edu/projects/game-abtesting/fdg2011/)
