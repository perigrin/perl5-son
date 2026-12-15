my %h = (k => 1); my $s = sprintf("%s %s", $h{k}, scalar(map { $_++ } values %h)); print "$s\n";
