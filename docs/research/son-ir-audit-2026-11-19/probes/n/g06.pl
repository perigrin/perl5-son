my $k = "k"; our %h = (k => "a"); $h{k} = $h{k} . ($h{$k} = "z"); print "$h{k}\n";
