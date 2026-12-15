our %h = (k => 1); sub t { local $h{k}; defined $h{k} ? 1 : 0 } print t(), $h{k}, "\n";
