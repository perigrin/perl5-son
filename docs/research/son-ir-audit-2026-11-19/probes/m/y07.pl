our %h = (k => "a"); sub f { $h{k} = "z"; "b" } $h{k} = $h{k} . f(); print "$h{k}\n";
