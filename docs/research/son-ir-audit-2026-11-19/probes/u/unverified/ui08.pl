my $s = "aab"; $s =~ /a/g; sub id { "@_" } print id(pos($s)), "\n"; print join(",", pos($s), pos($s)), "\n";
