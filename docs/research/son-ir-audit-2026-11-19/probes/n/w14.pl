our $n = 0; sub f { $n++; wantarray ? (1, 2) : 7 } my $s = f(); my @l = f(); print "$s @l $n\n";
