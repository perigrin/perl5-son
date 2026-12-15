my %h = (a => 1); ($h{a}, $h{b}) = ($h{b}, $h{a}); print defined $h{a} ? "d" : "u", $h{b}, "\n";
