my $s = "aab"; my @p; while ($s =~ /a/g) { push @p, sprintf("%d", pos($s)) } print "@p\n";
