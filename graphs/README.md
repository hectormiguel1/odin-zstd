# Graphs

`semantic/` holds the ideas behind the code.
Models wrote them and every one cites a line.
Whoever changes a cited line corrects the idea in the same pull request.

The local hook rebuilds `graphify-out/` after each commit, merge and checkout.
`graphify explain <symbol>` shows who calls a declaration and what it calls.
`grep -i <word> graphify-out/CONCEPTS.md` finds the idea behind a name.
Before a pull request, `semantic.py "$PWD" lost` lists ideas whose line is gone.

`graph.json` is the code graph, a tool makes it before every commit and nobody edits it by hand.
When it conflicts, take either side and commit again.
