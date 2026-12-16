# Diátaxis Framework Reference

## What is Diátaxis

Diátaxis (from Ancient Greek: dia = "across", taxis = "arrangement") is a systematic approach to technical documentation authoring. It prescribes approaches to content, architecture, and form based on a systematic understanding of documentation user needs.

Diátaxis identifies four distinct user needs and four corresponding forms of documentation:

- Tutorials
- How-to guides
- Technical reference
- Explanation

It places them in a systematic relationship and proposes that documentation should be organised around the structures of those needs.

Diátaxis solves problems related to:

- Content: what to write
- Style: how to write it
- Architecture: how to organise it

## The Two Axes

The Diátaxis map is built on two dimensions:

Axis 1 — What the content serves:

- Action: practical steps, doing
- Cognition: theoretical or propositional knowledge, thinking

Axis 2 — What the user is doing:

- Acquisition: study, learning a craft
- Application: work, applying an already-learned craft

The four documentation types sit at the intersections:

| Content serves | User is acquiring (study) | User is applying (work) |
| -------------- | ------------------------- | ----------------------- |
| Action         | Tutorial                  | How-to guide            |
| Cognition      | Explanation               | Reference               |

## The Four Types at a Glance

Tutorials — learning-oriented. The user is a student. The documentation is a lesson.
How-to guides — task-oriented. The user is a practitioner. The documentation is a recipe.
Reference — information-oriented. The user is working and needs facts. The documentation is a map.
Explanation — understanding-oriented. The user is reflecting. The documentation is a discussion.

## Tutorials

A tutorial is an experience that takes place under the guidance of a tutor. It is always learning-oriented.

A tutorial is a practical activity in which the student learns by doing something meaningful, towards some achievable goal. Its purpose is not to help the user get something done, but to help them learn. A tutorial is a lesson.

The student will acquire theoretical knowledge, understanding, familiarity, names of things, use of tools, workflows, concepts, and commands — not by being told, but through doing.

A tutorial serves the user's acquisition of skills and knowledge — their study.

The tutorial as a lesson:
A lesson entails a relationship between teacher and pupil. Learning takes place as the pupil applies themselves to tasks under the instructor's guidance. The teacher's explanations and recitations of fact are far less important than what the learner does and what happens.

A good lesson gives the learner confidence by showing them they can be successful.

The teacher's responsibilities:

- Define what the pupil is to learn
- Define what the pupil will do to learn it
- Guarantee the pupil's success

The pupil's only responsibility: be attentive and follow directions. There is no responsibility on the pupil to learn, understand, or remember.

The exercise must be:

- Meaningful: the pupil needs a sense of achievement
- Successful: the pupil must be able to complete it
- Logical: the path must make sense
- Usefully complete: the pupil must encounter all actions, concepts, and tools they need to become familiar with

Key principles for writing tutorials:

1. Show the learner where they'll be going. Allow the learner to form an idea of what they will achieve right from the start. Use: "In this tutorial we will create and deploy a scalable web application." Do not use: "In this tutorial you will learn…" — this is presumptuous.

2. Deliver visible results early and often. Every step the learner follows should produce a comprehensible result, however small. Understanding comes from being able to make connections between causes and effects.

3. Maintain a narrative of the expected. Keep providing feedback that the learner is on the right path: "You will notice that…"; "After a few moments, the server responds with…". Show example output. Flag likely signs of going wrong: "If the output doesn't show…, you have probably forgotten to…"

4. Point out what the learner should notice. Close the loops of learning by pointing things out in passing as the lesson moves along. Observing is an active part of a craft.

5. Target the feeling of doing. In all skill or craft, the accomplished practitioner experiences a joined-up purpose, action, thinking, and result. Ensure the tutorial's tasks tie together purpose and action so they become a cradle for this feeling.

6. Encourage and permit repetition. Learners return to and repeat an exercise that gives them success. Repetition is a key to establishing the feeling of doing. Make it possible for a step and result to be repeated.

7. Ruthlessly minimise explanation. A tutorial is not the place for explanation. The user is focused on correctly following directions and getting expected results. Explanation distracts and blocks learning. Provide a brief reason if needed ("We're using HTTPS because it's more secure") then link to full explanation elsewhere.

8. Focus on the concrete. Focus on this problem, this action, this result. The one thing our minds do spectacularly well is to perceive general patterns from concrete examples. All learning moves from the concrete and particular towards the general and abstract.

9. Ignore options and alternatives. Guide the learner to a successful conclusion. Ignore interesting diversions, different options, different ways. Your guidance must remain focused on what's required to reach the conclusion.

10. Aspire to perfect reliability. A tutorial must inspire confidence, which is built layer by layer and easily shaken. At every stage, when you ask the student to do something, they must see the result you promise. Your tutorial ought to be so well constructed that things cannot go wrong.

What a tutorial is not (anti-pedagogical temptations to avoid):

- Abstraction and generalisation
- Explanation
- Offering choices
- Providing information

The first rule of teaching: do not try to teach. Your job is to provide the learner with an experience that will allow them to learn. Give your learner things to do, through which they can learn. Only your pupil can learn.

Language of tutorials:

- "We …" — first-person plural affirms the relationship between tutor and learner
- "In this tutorial, we will …" — describe what the learner will accomplish
- "First, do x. Now, do y. Now that you have done y, do z." — no room for ambiguity or doubt
- "We must always do x before we do y because… (see Explanation for more details)" — minimal explanation with link
- "The output should look something like …" — give clear expectations
- "Notice that … Remember that … Let's check …" — orient and confirm
- "You have built a secure, three-layer hylomorphic stasis engine…" — describe and mildly admire what the learner accomplished

## How-to Guides

A how-to guide is a set of directions that guide the reader through a problem or towards a result. How-to guides are goal-oriented. They are task-oriented directions for an already-competent user.

Analogy: a recipe. A recipe doesn't teach you to cook. It assumes you know how to cook and guides you through a specific dish.

The user of a how-to guide knows what they want to accomplish. They need to know how to do it in this specific situation. They are at work, applying existing skill.

Core purpose: help the user perform an action safely and correctly. Examples: "How to calibrate the radar array", "How to configure SSL termination on the load balancer".

What a how-to guide is not:

- Not a tutorial: does not teach foundational concepts; assumes competence
- Not reference: does not aim for completeness; stays focused on the task

Key principles for writing how-to guides:

1. Focus on the task. Maintain laser focus on the specific task. Everything in the guide exists to help the user complete this specific goal.

2. Assume competence. The user already knows what they need to accomplish and why. They bring their own context and judgment. You do not need to explain the basics.

3. Address real problems. A how-to guide must address actual user needs rather than merely documenting tool mechanics. Do not write guides that simply explain obvious interface operations — tackle meaningful problems users actually face.

4. Allow for real-world complexity. Unlike a tutorial (which controls the environment), a how-to guide prepares for the unexpected. It may include conditional steps, alternatives, and edge cases.

5. Provide no more than necessary. Keep content actionable. Omit tangential explanation. If a concept needs explaining, link to explanation documentation.

6. Use titles that describe the outcome. "How to configure SSL termination" not "SSL termination". The title names the goal, not the tool or concept.

7. Respect the user's intelligence. The how-to guide does not hold the user's hand. It trusts them to bring their knowledge and make decisions appropriate to their situation.

Distinctions from tutorials:

| Aspect          | Tutorial                                     | How-to guide                                    |
| --------------- | -------------------------------------------- | ----------------------------------------------- |
| Purpose         | Help pupils gain basic competence            | Guide already-competent users on specific tasks |
| Path            | Single carefully-managed line                | May include branches and alternatives           |
| Setting         | Contrived learning environment               | Real-world conditions                           |
| Uncertainty     | Eliminates the unexpected                    | Prepares for it                                 |
| Responsibility  | Teacher's obligation                         | User's responsibility                           |
| Knowledge level | Assumes learner needs foundational grounding | Assumes user asks the right questions           |

Language of how-to guides:

- Use conditional imperatives: "If you are using SSL, do x; otherwise do y"
- Address the reader directly in second person: "Run the following command…"
- Name the goal in the title and opening line
- Reference external resources rather than duplicating information

## Reference

Reference guides are technical descriptions of the machinery and how to operate it. Reference material is information-oriented.

Reference material contains propositional or theoretical knowledge that a user looks to in their work. The user is at work and needs facts — firm platforms on which to stand while they work.

Analogy: a map. A map tells you what you need to know about the territory without having to go out and check the territory for yourself. Reference serves the same purpose for the product and its internal machinery.

The only purpose of a reference guide is to describe, as succinctly and orderly as possible.

Whereas the content of tutorials and how-to guides is led by the needs of the user, reference material is led by the product it describes.

Key characteristics:

- Austere: one hardly reads reference material; one consults it
- Authoritative: there should be no doubt or ambiguity
- Neutral: describes, does not instruct, explain, or opine
- Consistent: uses standard patterns throughout
- Structural: the structure of the documentation mirrors the structure of the product

Key principles for writing reference:

1. Describe and only describe. Neutral description is the key imperative. Do not explain why, do not instruct how to perform tasks, do not offer opinion. It is not a natural way of communicating — resist the pull to explain, instruct, or discuss.

2. Adopt standard patterns. Reference material is useful when it is consistent. Standard patterns are what allow users to use reference material effectively. Place material where users expect to find it, in a format they are familiar with. This is not a place to demonstrate vocabulary or stylistic range.

3. Respect the structure of the machinery. The structure of the documentation should mirror the structure of the product. The logical, conceptual arrangement of and relations within the code should help make sense of the documentation. Do not force documentation into an unnatural structure.

4. Provide examples. Examples are valuable ways of providing illustration that helps readers understand reference, while avoiding becoming distracted from the job of describing. An example of usage of a command is a succinct way of illustrating it without falling into explanation or instruction.

5. Be complete within scope. Within its defined scope, reference should be comprehensive. Users rely on reference for certainty.

6. Date what decays. Some reference describes machinery, which holds until the machinery changes. Some reference states measurements taken from a running system, which begins drifting the moment it is recorded. Both assert certainty, so measured reference must carry the date it was taken and what would invalidate it. An undated measurement claims a permanence it does not have.

Auto-generated reference:
Some reference material (such as API documentation) can be generated automatically by the software it describes. This is a powerful way of ensuring it remains faithfully accurate to the code. However, auto-generated reference alone is not sufficient documentation.

What reference should not contain:

- Instruction on how to perform tasks (that belongs in how-to guides)
- Explanation of why things are the way they are (that belongs in explanation)
- Tutorial material or learning sequences

Language of reference:

- "Django's default logging configuration inherits Python's defaults. It's available as django.utils.log.DEFAULT_LOGGING and defined in django/utils/log.py" — state facts about the machinery and its behaviour
- "Sub-commands are: a, b, c, d, e, f." — list commands, options, operations, features, flags, limitations, error messages
- "You must use a. You must not apply b unless c. Never d." — provide warnings where appropriate
- Prefer tables, lists, structured sections
- Use consistent heading levels and naming conventions throughout

## Explanation

Explanation is a discursive treatment of a subject that permits reflection. Explanation is understanding-oriented.

Explanation deepens and broadens the reader's understanding of a subject. It brings clarity, light, and context.

Analogy: Harold McGee's "On Food and Cooking" (1984). The book doesn't teach how to cook anything. It doesn't contain recipes and isn't a work of reference. Instead, it places food and cooking in the context of history, society, science, and technology. It's not a book you would read while cooking — you would read it when you want to reflect on cooking. After reading it, your understanding is changed. Your knowledge is richer and deeper.

The concept of reflection is important. Reflection occurs after something else, and depends on something else, yet brings something new — shines a new light on the subject matter.

Explanation is the only kind of documentation that it might make sense to read away from the product itself.

The perspective of explanation is higher and wider than the other three types. It does not take the user's eye-level view (as in a how-to guide) or a close-up view of the machinery (like reference). Its scope is a topic — an area of knowledge that has to be bounded in a reasonable, meaningful way.

Explanation and understanding:
No practitioner of a craft can afford to be without understanding of that craft. Explanation is not a luxury. Without it, the practitioner's knowledge of their craft is loose, fragmented, and fragile.

Understanding doesn't come from explanation, but explanation is required to form the web that holds everything together.

Your explanation documentation does not need to be called "Explanation". Alternatives include:

- Discussion
- Background
- Conceptual guides
- Topics

Titles: each explanation document should have an implicit "about" in front of it. Example: "About user authentication", "About database connection policies".

Key principles for writing explanation:

1. Make connections. When writing explanation you are helping to weave a web of understanding for your readers. Make connections to other things, even to things outside the immediate topic, if that helps.

2. Provide context. Provide background and context: explain why things are so — design decisions, historical reasons, technical constraints. Draw implications, mention specific examples.

3. Talk about the subject broadly. Discussion includes: the bigger picture, history, choices and alternatives, possibilities, reasons and justifications, why certain approaches exist.

4. Admit opinion and perspective. All human activity and knowledge is invested with opinion, with beliefs and thoughts. The reality of any human creation is rich with opinion, and that needs to be part of any understanding of it. Explanation can and must consider alternatives, counter-examples, or multiple different approaches to the same question. Think of explanation as discussion: discussions can consider and weigh up contrary opinions.

5. Keep explanation closely bounded. Explanation tends to absorb other things. The writer, intent on covering the topic, feels the urge to include instruction or technical description. But documentation already has other places for these. Allowing them to creep into explanation interferes with it and removes them from view in the correct place.

What explanation is not:

- Not instructions for performing tasks (that belongs in how-to guides)
- Not a description of the machinery (that belongs in reference)
- Not a learning sequence (that belongs in tutorials)

Language of explanation:

- "The reason for x is because historically, y …" — explain
- "W is better than z, because …" — offer judgements and even opinions where appropriate
- "An x in system y is analogous to a w in system z. However …" — provide context that helps the reader
- "Some users prefer w (because z). This can be a good approach, but…" — weigh up alternatives
- "An x interacts with a y as follows: …" — unfold the machinery's internal secrets, to help understand why something does what it does

## The Compass

The compass is a decision tool for classifying documentation. It is a truth-table that breaks down a complex, two-dimensional problem into simpler components and provides authors with a course-correction tool.

Use the compass when you face the question: "what form of documentation is this?" or "what form of documentation is needed here?" — without an obvious answer. It forces reconsideration and is particularly effective when you suspect you're doing one thing but feel troubled by doubt or difficulty.

The compass table:

| If the content…   | …and serves the user's… | …then it must belong to… |
| ----------------- | ----------------------- | ------------------------ |
| informs action    | acquisition of skill    | a tutorial               |
| informs action    | application of skill    | a how-to guide           |
| informs cognition | application of skill    | reference                |
| informs cognition | acquisition of skill    | explanation              |

How to use the compass — ask two questions in sequence:

Question 1: Does this content inform action or cognition?

- Action: practical steps, doing, what the user does
- Cognition: theoretical or propositional knowledge, what the user thinks or knows

Question 2: Does this serve acquisition or application?

- Acquisition: study, the user is learning a new skill or body of knowledge
- Application: work, the user is applying an already-learned skill

The answers determine the documentation type.

Flexible terminology:

- "action" = practical steps, doing
- "cognition" = theoretical or propositional knowledge, thinking
- "acquisition" = study
- "application" = work

The compass applies equally to:

- User situations where documentation is needed
- Existing documentation that needs improvement or relocation

Questions can be applied at different scales — from individual sentences to entire documents.

## Distinguishing Tutorials from How-to Guides

The distinction is not about complexity. Both basic and advanced content can appear in either format — it depends on whether the user needs to learn or to accomplish something specific.

A tutorial serves the user at study (acquiring skills). A how-to guide serves the user at work (applying existing skills).

The key test: is the user a learner, or are they a practitioner trying to get something done?

Learner (tutorial):

- May not know what questions to ask
- Needs foundational experience
- Needs a controlled environment
- Needs the teacher's guidance and responsibility
- Success means learning, not just completing the task

Practitioner (how-to guide):

- Knows what they want to accomplish
- Has existing competence
- Operates in real-world conditions
- Is responsible for their own decisions
- Success means accomplishing the specific task

A common error: conflating tutorials with how-to guides. Many products label how-to guides as "tutorials", which fails both user types. A tutorial that tries to be a how-to guide fails learners who need a proper learning experience. A how-to guide that tries to be a tutorial fails practitioners who need direct guidance.

## Distinguishing Reference from Explanation

Both reference and explanation belong to the theory half of the Diátaxis map — neither contains steps to guide the reader; both contain theoretical knowledge.

The difference is the same as the difference between tutorials and how-to guides: acquisition vs. application. Study vs. work.

Reference: what a user needs to help apply knowledge and skill while they are working.
Explanation: what a user needs to help acquire knowledge and skill — study.

Rules of thumb:

- If it's boring and unmemorable, it's probably reference.
- Lists of things (classes, methods, attributes) and tables of information will generally belong in reference.
- If you can imagine reading something in the bath, it's probably explanation.
- If you can imagine asking a friend "Can you tell me more about <topic>?", what they say is most likely explanation.

The real test: is this something someone would turn to while working, while actually executing a task? Or is it something they'd need once they have stepped away from work and want to think about it?

A common error: explanatory material scattered in parcels throughout reference sections. This is bad for the reference (interrupted by digressions) and bad for the explanation (not allowed to develop appropriately and do its own work).

## Applying Diátaxis

Diátaxis relies on theoretical principles but understanding them deeply is not necessary for effective use. Core principles can be grasped intuitively. Begin applying ideas immediately rather than waiting for complete understanding. Understanding develops through iterative practice and reflection.

Diátaxis is not a scheme into which documentation must be placed — four boxes. It posits four different kinds of documentation, around which documentation should be structured. This does not mean there must be simply four divisions of documentation in the hierarchy, one for each category.

Diátaxis should be understood as an approach, a way of working with documentation, that identifies four different needs and uses them to author and structure documentation effectively.

Basic structure of a documentation set:

Home (landing page)

- Tutorial (landing page)
  - Part 1
  - Part 2
  - Part 3
- How-to guides (landing page)
  - Guide A
  - Guide B
- Reference (landing page)
  - Component A
  - Component B
- Explanation (landing page)
  - Topic A
  - Topic B

This structure can be extended by adding layers of hierarchy as needed.

Contents pages:

- Provide an overview of the material they encompass
- Should introduce sections, not merely list them
- Lists longer than roughly seven items should be broken up
- Headings and introductory text catch the eye and provide context

Two-dimensional problems:
When the documentation structure encounters another dimension (different user types, different deployment environments, different platforms), Diátaxis still applies. Ask: what is the product as it is for the user? If the product is effectively different things for different users, let that be the starting point. The structure does not need to be simple — it needs to be logical and user-centred, and must not muddle up its different forms and purposes.

User-first thinking:
Diátaxis is underpinned by attention to user needs. What must be documented is the product as it is for the user — in their hands and minds. How creators conceive the product is less relevant.

## Quick Classification Guide for AI Agents

Use this section to quickly determine what type of documentation to write or how to classify existing content.

A piece of content is a TUTORIAL if:

- It is structured as a learning experience
- It assumes the reader is new to the subject
- It takes the reader through a series of steps to a defined outcome
- Its success is measured by what the reader learns, not just what they produce
- It requires the author to be responsible for the reader's success
- It avoids choices, diversions, alternatives
- It is written in first-person plural ("we")

A piece of content is a HOW-TO GUIDE if:

- It addresses a specific, named task or goal
- It assumes the reader already knows what they want to do
- It addresses real-world complexity and may include conditional steps
- Its title names the goal (starts with "How to …")
- It does not teach foundational concepts

A piece of content is REFERENCE if:

- It describes the machinery of the product
- It is structured to mirror the structure of the product
- It is consulted, not read
- It is austere, neutral, authoritative
- It contains facts: commands, options, parameters, return values, error messages
- It avoids instruction and explanation

A piece of content is EXPLANATION if:

- It discusses a topic rather than describes, instructs, or guides
- It can be read away from the product
- It makes connections, provides context, weighs alternatives
- Its title could have "About" in front of it
- It admits perspective and opinion where useful

Signs of a classification error:

- A "tutorial" with no clear learning outcome or that simply lists steps for an existing user: likely a how-to guide
- A "reference" page that explains why things are designed a certain way: the explanation part should be moved to an explanation document
- An "explanation" page that contains step-by-step instructions: the instructions should be moved to a how-to guide or tutorial
- A how-to guide that teaches from scratch: likely should be a tutorial, or has tutorial content mixed in
- Any page that seems to be trying to do two things at once: it should be split
