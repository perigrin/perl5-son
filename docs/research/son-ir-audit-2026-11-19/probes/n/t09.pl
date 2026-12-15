our %h = (k => "a"); $h{k} = $h{k} . ($h{k} =~ tr/a/z/); print "$h{k}\n";
