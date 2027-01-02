# From reviewed context to a testable slice

Combine [Cole Medin's context engineering](https://www.youtube.com/watch?v=amEUIuBKwvg&t=1116s)
with the [Pocock interview and PRD](pocock.md). Resolve ambiguous requirements
first. Keep the approved brief, a relevant example and the test contract
together. A plan describes expected results. Only actual runs supply evidence.

## Offline rehearsal

From the checkout, use a fresh directory. Shell redirection truncates files,
so never redirect a draft over an active queue.

```sh
work=$(mktemp -d)
dart agent.dart delivery prp examples/pocock/plan.json > "$work/draft.json" &&
  dart agent.dart delivery init "$work/draft.json" > "$work/state.json" &&
  dart agent.dart delivery next "$work/state.json"
```

The example uses a synthetic revision and order fingerprint. Replace the input
with a reviewed plan for real work. The optional issue field named `prp`
holds the order reference, shared context and three test-first steps. The
slice's behavior becomes its acceptance criterion. Existing queues still work.

## Prepare a real plan

1. In Software Factory, export a work order for the target commit. Run
   `factory order prp order.json > template.json`. Inspect the goal, scope,
   boundaries and expected tests. Add a short source example and the relevant
   documentation excerpt. Keep secrets out of the brief.
2. Fill the template manually or combine the template, order, approved PRD
   and excerpts in a private brief. With a trusted Ollama endpoint, run the
   following from the dai checkout.

```sh
dart agent.dart workflow run examples/pocock/generate-prp.json --stdin --max-requests 3 < brief.txt > proposed.json
```

Two parallel assessments inspect context and test coverage. The final step
receives both. Resolve questions and review every proposed slice, dependency
and test. The model sees only the supplied text. Never accept invented files
or treat its output as permission to run a command.

3. Run `factory order prp order.json proposed.json > plan.json` with the
   original export. Review the resulting plan. Use it instead of the sample
   in the rehearsal above. Without Software Factory, follow the sample shape
   and supply the SHA-256 of your reviewed source order as orderHash. It is
   a reference, not a signature. The importer validates shape, not authorship.
4. Use [manual TDD and independent review](delivery.md) or configure
   [isolated workers](autonomous.md) separately. Each issue carries its own
   context. Keep the expanded queue under 64 KiB with room for events.
   Split large orders. Only configure tasks you want the worker to run.

Automatic delivery compares each selected PRP's repository to the operator
configuration and its revision to local HEAD before model work. After a
merge, re-plan remaining work on the new base in a fresh queue. Archive the
original evidence. Inspect real red, green and refactor runs, request an
independent review and leave approval to the separate release owner.
