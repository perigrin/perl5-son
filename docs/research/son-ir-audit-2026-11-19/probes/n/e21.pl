my %h = (a => 1); eval { delete $h{a}; die "d\n" }; print exists $h{a} ? "y" : "n", "\n";
