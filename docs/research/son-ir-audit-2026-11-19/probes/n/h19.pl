my %h = (k => [1]); push @{ $h{k} }, 2; my $r = $h{k}; push @$r, 3; print "@{ $h{k} }\n";
