use List::Util qw(max min sum first); my @a = (3, 9, 2); print max(@a), min(@a), sum(@a), first { $_ > 2 } @a; print "\n";
