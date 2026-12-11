# Evals (guide Step 28)

Add these after feature 001 ships. Each eval task runs on BOTH lanes and is
scored on outcome (did it work?) and trajectory (ran tests, stayed in lane,
edited nothing locked).

```text
evals/
  run.sh          # runs each task with LANE=antigravity or LANE=claude
  RUBRIC.md       # task success, tool use, trajectory compliance, hallucination
  tasks/<id>/prompt.md · check.sh · trajectory.sh
```

Every production incident and every bug fix adds one eval task.
