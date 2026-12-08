my @a = (1, 2, 3); sub g { return wantarray ? @a : \@a } my @l = g(); my $s = g(); print scalar(@l), ref($s), "\n";
