# Ticket 2: Gitleak

Ticket 1 pointed straight at the deploy pipeline behind it: a web app
whose `.git` directory is still sitting on the live server, same as
the day someone forgot to exclude it from the deploy. Dana's ticket
calls it "the one that should scare everyone, and doesn't, because
nobody's looked."

A real `git clone` against the live directory recovers a deploy
secret that was committed, then removed in a later commit — except
removing a file from `HEAD` never removes it from history. The
secret unlocks an admin panel nobody advertises, but nobody hid
either.

Dana's note here is short: "Whoever wrote the deploy script trusted
`.gitignore` to do a security team's job. It hasn't. It found me a
password instead." Ticket 3 is next in her queue.
