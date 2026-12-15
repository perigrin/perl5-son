my %h = (k => 1); my $s = sprintf("%s|%s", $h{k} // "u", (delete $h{k})); print "$s\n";
