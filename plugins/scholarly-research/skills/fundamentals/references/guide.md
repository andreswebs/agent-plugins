# The guide

One Markdown file, written for the reader who will study from it. They may not
be the person who asked for it, and have not seen the conversation.

## Layout

```markdown
# Fundamentals for <target>

- **Target:** <what the reader will be able to follow or do; "(assumed)" if
  nobody confirmed it>
- **Source:** <full citation, or "none: built from a topic">
- **Floor:** <one line naming the subjects taken as known>
- **Readings:** <n> checked, <n> text only, <n> unchecked, on <date>

## Outcomes

<Loose topics only: the numbered outcomes the anchors refer to.>

## The path at a glance

| # | Topic | Unlocks | Needs | Usually taught |
| - | ----- | ------- | ----- | -------------- |

<Then one line on how to use it: try each self-check first, and skip the entry
if you can answer it.>

## Main path

<Coursework entries, in order.>

## Bridge to the field

<Groundwork entries, numbered on from the main path. If there are none, say so.>

## Answers

<One short answer per self-check, under the entry's number.>

## Why these topics

<The ledger: anchor, concept, cited or assumed, entry number. Then the topics
considered and left out, each with its reason.>
```

"Needs" lists entry numbers, or "floor".

## An entry

```markdown
### 2. Markov chains

- **Unlocks:** Section 3.1, where the paper moves from reasoning that depends on
  every earlier thought to states where each depends only on the one before.
- **Needs:** 1 (conditional probability)
- **How deep:** the Markov property, states and transition probabilities, and why
  the joint probability of a chain factorises into one-step terms. Skip absorbing
  and ergodic chains: the paper never uses long-run behaviour.
- **Usually taught:** second or third year, in a probability or stochastic
  processes course.
- **Read:** Grinstead and Snell, *Introduction to Probability*, Section 11.1.
  Free to read. `checked`: <https://math.dartmouth.edu/~prob/prob/prob.pdf>
- **Self-check:** A walker's next step depends on its last two positions. Is the
  sequence of positions a Markov chain? Can you redefine the state to make it one?
```

Its answer, in the Answers section:

```markdown
**2.** No: the current position alone does not settle the next step's
distribution. Yes: take the pair (previous position, current position) as the
state.
```

The links and dates in the guide are for the reader; the same texts, as data,
go to the [readings file](readings.md).

## Self-checks

A self-check lets the reader skip an entry safely, so it tests the depth the
entry asks for:

- It needs the topic used, not its definition recalled. The example above cannot
  be answered by someone who only knows that "Markov means memoryless".
- It matches the anchor: whoever answers it can follow the passage.
- It takes a few minutes and has an answer short enough to check against.
- One or two questions per entry.

Work each answer out before writing it down. A wrong answer sends the reader
past something they need.
