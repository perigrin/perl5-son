sub f { 1 } my %h; f($h{k}); print exists $h{k} ? "e" : "n", "\n";
