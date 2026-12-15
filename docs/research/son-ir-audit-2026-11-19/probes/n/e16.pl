my $x = 0; sub f { $x++; die "a\n" if $x < 3; $x } my $r; until (defined($r = eval { f() })) { } print "$r\n";
