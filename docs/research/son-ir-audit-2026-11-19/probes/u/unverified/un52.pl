my $s = "aab"; $s =~ /a/g; my @l = map { $_ } pos($s); print "@l\n";
