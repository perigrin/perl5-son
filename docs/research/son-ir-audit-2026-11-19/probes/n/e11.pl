our $x = 1; my $ok = eval { local $x = 2; $x = 3; die "q\n" }; print "$x\n";
