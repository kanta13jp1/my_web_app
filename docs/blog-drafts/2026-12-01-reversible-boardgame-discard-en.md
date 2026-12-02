---
title: "Undo a tabletop game's discard by saving its position"
tags: gamedev,programming,testing
published: false
---

## Start with a tiny play sequence

Place cards amber, birch, and cedar in a player's hand, in that order. Discard birch. The remaining hand reads amber, cedar. If the app implements undo by appending birch, the pre-discard order changes to amber, cedar, birch. Even if the rules treat hand order as cosmetic, rearranging cards during undo can confuse a player who organized their options before deciding.

A discard record can store the card identifier, the hand slot, and the destination pile. Undo removes that identifier from the destination and inserts it at the saved slot. Saving the identifier matters when two card instances have the same artwork. Saving the source index matters when players can organize their hands. Together, those fields make the inverse action precise for this small rule.

## Place undo boundaries around information changes

Consider a draw after a discard. Letting a player draw a hidden card, undo the discard, and reconsider their original choice changes the information they have. That is a rules question rather than an array question. Decide when the game seals earlier moves. A local practice mode may allow a generous reset. A competitive game may stop undo as soon as hidden information is revealed or another player acts.

Also define the expected order for the action history. A simple last-in-first-out stack means the most recent reversible move is undone first. If someone rearranged their hand after discarding, that rearrangement may need its own undo record or a rule that seals earlier undo. Avoid silently inserting into whatever hand happens to exist.

## Check the restored position, not only card counts

Write a fixture with repeated card art but distinct card IDs. Capture the ordered hand and the destination pile, perform the discard, and then undo it. Assert that both ordered collections return to their captured values. Then add a draw and check that an undo attempt stops at the chosen boundary. Card counts will remain useful, but the identity and ordering assertions reveal mistakes that a count cannot detect.

## A fixture with repeated card faces

Give two cedar cards distinct identifiers, Cedar-17 and Cedar-28. A hand begins as Cedar-17, Amber-03, Cedar-28, Birch-12. Discard Cedar-28 from slot 2, using zero-based indexing. Suppose an earlier discard already placed Cedar-41 in the destination pile. Undo must remove Cedar-28 and preserve Cedar-41. Searching by the face name would select Cedar-41 first and silently replace one player's card with another instance.

| Moment | Ordered hand | Discard pile |
| --- | --- | --- |
| Before | Cedar-17, Amber-03, Cedar-28, Birch-12 | Cedar-41 |
| Discard | Cedar-17, Amber-03, Birch-12 | Cedar-41, Cedar-28 |
| Undo | Cedar-17, Amber-03, Cedar-28, Birch-12 | Cedar-41 |

Include one failing fixture where Cedar-28 is absent from the discard pile. That missing instance indicates stale or inconsistent state. An undo operation should report the inconsistency without inserting a new copy. Verify both collections after the rejected operation. Neither should change. A second rejected case uses slot 9 with a three-card hand. Returning an error for that impossible position prevents a corrupted log entry from quietly turning into an append.
