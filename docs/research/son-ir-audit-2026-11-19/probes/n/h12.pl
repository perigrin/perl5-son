my %h = (a => 1, b => 2); my @v = @h{qw(a b)}; $h{a} = 9; print "@v\n";
