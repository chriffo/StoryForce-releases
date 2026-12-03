# StoryForce table rules, version 2

Two players, optional spectators (see *Watching*), no account currency. Both players choose Ready before cards are dealt. Each table is independent. Closing the overlay preserves your seat; leaving or disconnecting forfeits an active match. Turns and between-hand readiness expire after 90 seconds, unless the table's clock is turned off: either player may choose **NO CLOCK** before the deal (a change clears both players' Ready), and then turns and readiness never expire. Waiting and finished tables expire after 120 seconds with or without the clock; before the deal, every choice a player makes (a side deck, the clock, Ready, or building a deck) starts those 120 seconds again. Matches are not saved across map changes or server restarts.

## Pazaak

Reach a higher total than your opponent without exceeding 20. First to win three sets wins the match; tied sets award neither player a win. A main card is drawn automatically at the start of your turn. You may play one side card, then end your turn or stand. Busting is resolved when you end or stand, so a negative card can rescue a total over 20. Reaching exactly 20 stands automatically. Your four side cards last for the entire match and are not replenished between sets. These core mechanics follow the [official Knights of the Old Republic manual, Pazaak section](https://steamcdn-a.akamaihd.net/steam/apps/32370/manuals/KOTORI_Manual.pdf?t=1436892381).

This example fixes the following table conventions:

- Each set uses a freshly shuffled shared 40-card main deck: four of each value 1–10. The first starter is random, then starters alternate each set.
- Choose one ten-card side deck before readiness: a preset, or your own custom deck. Balanced has one each of −5…−1 and +1…+5; Positive has two each of +1…+5; Negative has two each of −1…−5. Four cards are randomly selected from the chosen deck. Your choice and your deck are private: neither the opponent nor a watcher sees them. Changing your deck clears your own Ready only.
- A **custom deck** is exactly ten cards chosen from plus cards +1…+6, minus cards −1…−6 and **flip cards** ±1…±6, with at most two copies of any one card (a +3, a −3 and a flip 3 are three different cards) and at most two flip cards. Each player keeps one custom deck: on their StoryForce account when logged in, otherwise for as long as they stay on the server (logging in then keeps it on the account). The server checks a deck when it is saved and again before every deal; a deck that breaks a rule is refused and never dealt.
- A plus or minus side card has a fixed sign. A **flip card**'s sign is chosen as it is played: ±3 played as −3 counts −3. On the board it shows the sign chosen and stays marked as a flip card for both players and watchers. Special expansion cards (double, tiebreaker and the like) are outside this example.
- A board holds at most nine cards, including side cards. Completing nine cards without busting immediately wins the set; a ninth card that busts immediately loses. There is no tenth card to rescue it.
- Standing stops further draws. If the opponent is standing, ending or standing with a higher valid total wins. When both stand, the higher total wins; equal totals tie.

## Classic Sabacc

This is **Classic Sabacc with explicit StoryForce house rules**, aiming for **+23 or −23**. It is not Kessel or Corellian Spike, and does not claim to reproduce every published Classic rulebook.

The deck has 76 distinct cards: four suits of positive values 1–15, plus two each of 0, −2, −8, −11, −13, −14, −15 and −17. Published approaches to shifts, calling and fields differ; [Hyperspace Props' Classic rules](https://hyperspaceprops.com/wp-content/uploads/2021/11/Sabacc-Rules-1.1.pdf) provide another reference. The decisions below are the executable rules for this example.

### Match, pots and betting

- Each player starts with 100 virtual chips. Play five hands, or stop after a hand if either player has fewer than two chips. The highest final chip balance wins the match; equal balances tie.
- Each hand starts with two private cards per player. Each pays one chip into the hand pot. If the Sabacc pot is empty, each also pays one chip into it. The initial lead is random; it alternates each hand and stays fixed across that hand's rounds.
- Each round begins with betting. Either check or make one fixed two-chip bet. Two checks end betting. After a bet, the other player must match two chips or fold. There are no raises, all-ins or side pots. A player unable to match must fold.
- Folding awards the hand pot to the opponent and does not reveal either hand. The Sabacc pot carries forward.

### Cards, fields, shifts and calling

- After betting, each player gets a card turn. Before their main action they may make one field choice: protect one card, move protection, or clear it. At most one card per player is protected; its value is public. Protection persists across turns. A protected card cannot be exchanged.
- The main action is draw one card, exchange one unprotected card, hold, fold, or call the hand. A hand is capped at nine cards. Exchanged cards are discarded until a shift or deck recycling; drawing does not immediately bomb a hand.
- After both card turns, roll two six-sided dice. On doubles, collect the remaining deck, discards and all unprotected cards, shuffle, and redeal the same number of unprotected cards to each player. Protected cards retain their identities and slots. The new deck contains the remainder. Other rolls leave hands unchanged.
- Calling becomes available on round four, after three completed rounds. It uses your main action. The opponent gets one final card turn, followed by a final shift roll and showdown. There is no further betting. If nobody calls, round six ends with a shift roll and forced showdown.

### Showdown and settlement

1. An exact three-card **Idiot's Array: 0, +2, +3** wins over every other hand.
2. Otherwise, a total of exactly **+23 or −23** is Pure Sabacc.
3. Otherwise, the valid total with the greatest absolute value wins. A total of zero, above +23 or below −23 bombs. Between equally ranked positive and negative totals of the same magnitude, positive wins. Exact remaining ties split the pot; an odd chip goes to the hand's lead player. There is no sudden-death draw.
4. Each bombed player pays one chip into the Sabacc pot. A caller who does not win outright pays one additional chip into it, including on a tie. Payments stop at zero; no debt is created.
5. The winner takes the hand pot. Winning Pure Sabacc or Idiot's Array also takes the Sabacc pot. Tied special winners split both. If both players bomb, the hand pot moves into the Sabacc pot.
6. At match end, any unclaimed pots are returned in equal shares, with an odd chip going to the current lead, before comparing final chip balances. A forfeit awards both pots and the match to the remaining player, without revealing hidden cards.

The fixed stakes, single field slot, round/hand caps, split ties, penalties and final pot refund are deliberate table choices. All 200 chips remain inside the match. There is no purchase, withdrawal, prize, account debit or persistent balance.

## Watching

Up to eight other players may watch any table, open or in play. Watchers see only public information: in Pazaak both boards, totals, standing, set wins and how many side cards each player still holds (never the cards); in Sabacc each player's card count, protected card, chips, pots, betting, dice, round and hand number, and both hands only when a showdown reveals them (never after a fold or forfeit). A seated player sees the same plus their own side cards or hand. A watcher cannot act in the game, does not count towards readiness, turns or time limits, and returns to the lobby when the table closes. A seated player cannot watch, and a watcher must stop watching before creating or joining a table.
