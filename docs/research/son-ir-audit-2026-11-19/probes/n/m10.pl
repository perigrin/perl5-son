"ab" =~ /(a)/; sub f { "b" =~ /(b)/; 1 } my $s = $1 . f(); print "$s\n";
