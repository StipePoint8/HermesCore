# HermesCore

Already track your workouts somewhere else? Enter one workout to see the next weight and reps, read the reason, then change the input to see what the planner does. HermesCore is a standalone Swift library with a bundled exercise catalog and source references. The demos run locally with Swift 6+ on macOS 14+ and need no account, API key, history import or iPhone app.

![Hermes Coach simulator screenshot showing a 120 kg squat top set, eight reps last time and a target of nine.](docs/images/squat-set-card.png)

*The set card is from the companion iPhone app using sample training data. The commands below run the Swift engine locally.*

## Try the next-workout demo

```sh
git clone https://github.com/StipePoint8/HermesCore.git
cd HermesCore
swift run hermes-next
```

The example logs three goblet-squat sets with one 8 kg dumbbell, 12 reps per set and two reps in reserve. It makes both decisions from the same `WorkoutRecord`. The available weight increment is the only input that changes.

<details>
<summary>See the demo output, decision rules and research links</summary>

```text
Goblet squat · range 8–12 reps · one dumbbell
Last workout: 8 kg × 12/12/12 reps · 2 reps in reserve on each set

Step 0,5 kg · next available 8,5 kg
  Target: 3 × 10 at 8,5 kg · 2 reps in reserve
  Rule: +0,5 kg because every set hit 12 at RIR ≥ 1.
  Why: All prescribed sets reached 12 reps with at least one good rep left. Next: 8,5 kg for 10 reps; the first working set checks whether it fits today.
  Source: Progressive overload without progressing load? The effects of load or repetition progression on muscular adaptations. https://pubmed.ncbi.nlm.nih.gov/36199287/

Step 2 kg · next available 10 kg
  Target: 3 × 13 at 8 kg · 2 reps in reserve
  Rule: Build to 17 reps before the +2 kg jump.
  Why: Every set reached the top of the range, but the next loadable step (10 kg) is more than 10 % of this load. Build reps first: aim for 13, up to 17, then move to 10 kg and restart at 8. Short trials found gains from increasing reps or load. The 10 % cutoff is a Hermes rule.
  Source: Progressive overload without progressing load? The effects of load or repetition progression on muscular adaptations. https://pubmed.ncbi.nlm.nih.gov/36199287/
  Source: Effects of Resistance Training Overload Progression Protocols on Strength and Muscle Mass. https://pubmed.ncbi.nlm.nih.gov/38286426/
```

The terminal output above is excerpted from a run. The small-step decision prints additional sources.

</details>

Try a different workout. `--weight` and `--step` take kilograms with a decimal point. `--reps` accepts one count for all three sets or three comma-separated counts. Omit `--step` to compare both default increments again. Displayed weights follow your system locale.

```sh
swift run hermes-next --weight 10 --reps 12,11,10 --step 2
```

![Two runs of the same three sets of 12 at 40 kg. With 2 kg steps the target is three sets of 10 at 42 kg. With 8 kg steps the target is three sets of 13 at 40 kg.](docs/images/dumbbell-steps.png)

Reproduce the two targets in the figure:

```sh
swift run hermes-next --weight 40 --reps 12 --step 2
swift run hermes-next --weight 40 --reps 12 --step 8
```

The CLI keeps the exercise, three working sets, normal readiness and two logged reps in reserve fixed. It assumes a regular dumbbell weight grid. The library uses the most recent comparable work on the same setup and can hold a target after incomplete work, a long break, or other readiness and technique signals.

### Why the coarse step behaves differently

Progressing repetitions at the same load improved strength and muscle size in short resistance-training trials. Their populations, exercises and durations constrain how far those results generalize. [Plotkin et al.](https://pubmed.ncbi.nlm.nih.gov/36199287/), [Chaves et al.](https://pubmed.ncbi.nlm.nih.gov/38286426/)

In the demo's double-progression rule, a load jump above 10% first extends the rep range by up to five. When all the relevant work reaches that ceiling and the other checks pass, the rule tries the next weight at the bottom of the usual range. The 10% threshold and five-rep extension are implementation choices. Different schemes and exercise types have their own rules.

## Plan a week

```sh
swift run hermes-week
swift run hermes-week dumbbells flat-bench
swift test
```

`hermes-week` shows two gym sessions and a bodyweight session from a fixed calendar example. For library use, add this repository as a Swift package and import `HermesCore`. The [next-workout source](Sources/HermesNext/main.swift) builds a real `WorkoutRecord`, calls `LoadResolver` for the available weight and calls `PlanningEngine` for the target, rule and source IDs.

If a target looks wrong, share the exercise, previous sets, available weights, actual target and expected target. An invented or anonymous workout is enough. [Open a progression issue](https://github.com/StipePoint8/HermesCore/issues/new?template=progression.md)

## License

Project code is MIT. BodyParts3D, © The Database Center for Life Science licensed under CC Attribution 4.0 International. Hermes includes selected, adapted structures. The bundled notices describe the conversion and source release. [MIT license](LICENSE), [BodyParts3D attribution](Sources/HermesCore/Resources/ANATOMY-LICENSE.txt), [CC BY 4.0](Sources/HermesCore/Resources/CC-BY-4.0.txt)
