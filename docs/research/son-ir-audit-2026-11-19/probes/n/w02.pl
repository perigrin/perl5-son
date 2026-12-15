our @r; sub f { push @r, wantarray ? "L" : "S" } my @x = f(); my $y = f(); print "@r\n";
