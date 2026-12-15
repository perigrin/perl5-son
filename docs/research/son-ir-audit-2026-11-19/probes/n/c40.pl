my %h = (k => "a"); sub f { $h{k} = "z"; "b" } $h{k} .= f(); print "$h{k}\n";
