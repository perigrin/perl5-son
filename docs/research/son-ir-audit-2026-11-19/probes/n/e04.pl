my %h; eval { $h{a} = 1; die "d\n"; $h{b} = 2 }; print join(",", sort keys %h), "\n";
