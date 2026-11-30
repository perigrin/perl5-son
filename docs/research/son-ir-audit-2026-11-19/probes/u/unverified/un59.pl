my $s = "aab"; my @p; while ($s =~ /a/g) { push @p, map { $_ } pos($s) } print "@p\n";
