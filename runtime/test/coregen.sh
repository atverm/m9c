#!/bin/sh
# coregen records runtime/test/coregold/*.core, the cores coregold.sh
# compares against: `m9c --core' of every program in genforms/, in corefix/ and of
# every program regions.owed names.
#
# It is a script of its own on purpose, as reviewgen.sh is: a gate
# that regenerates what it compares against cannot fail.  Run it when
# the lowering changes, or a fixture.  READ THE DIFF, and commit it
# with the change.  A record whose program is gone is removed.
cd "$(dirname "$0")" || exit 1
exec sh ./coregold.sh RECORD
