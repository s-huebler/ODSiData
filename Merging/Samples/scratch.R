# Plotting before/after correction

```{r}
debiasm_ps <- debiasm_correct(filtered_ps)
```

```{r}
check_phyloseq(debiasm_ps)
```

## Full cohort

### Bray

```{r}
plot_beta_correction("!is.na(study)", 
                     ord_method = "bray",
                     phylo_obj = filtered_ps,
                     rare_depth = 900)
```
### Weighted Unifrac

```{r}
plot_beta_correction("!is.na(study)", 
                     ord_method = "wunifrac",
                     phylo_obj = filtered_ps,
                     rare_depth = 900)
```

## Exclude Ingham

```{r}

without_ingham <- plot_beta_correction("study != 'Ingham'", 
                                       ord_method = "wunifrac",
                                       phylo_obj = filtered_ps,
                                       rare_depth = 900)


```

```{r}
print(without_ingham)
```

```{r}
baseline_without_ingham <- 
  plot_beta_correction("study != 'Ingham' & timepoint %in% c('conditioning', 'transplant')", 
                       ord_method = "wunifrac",
                       phylo_obj = filtered_ps,
                       rare_depth = 900)
```

```{r}
before_engraftment<- 
  plot_beta_correction("timepoint!='follow-up'", 
                       ord_method = "wunifrac",
                       phylo_obj = filtered_ps,
                       rare_depth = 900)
```

# Baseline

```{r}
baseline_ps <- subset_ps_func(filtered_ps,
                              "timepoint %in% c('pre-conditioning','conditioning', 'transplant') & disease != 'none'")
print(baseline_ps)
```

```{r}
baseline<- plot_beta_correction("!is.na(study)", 
                                ord_method = "wunifrac",
                                phylo_obj = baseline_ps,
                                rare_depth = 900)
```

```{r}
baseline_adults_viz <- plot_beta_correction("!is.na(study) & age >= 17 & study != 'DAmico'", 
                                            ord_method = "wunifrac",
                                            phylo_obj = baseline_ps,
                                            rare_depth = 900)
```

```{r}
baseline_adults <- plot_beta_correction("!is.na(study) & age >= 17", "wunifrac", baseline_ps, label_corner = "br") 
```

```{r}
baseline_adults_ps <- subset_ps_func(baseline_ps,
                                     "!is.na(study) & age >= 17")

baseline_adults_genus <- vizualize_collapse_dots(baseline_adults_ps, "Genus",
                                                 id_col_name = "sample.id", cohort_col_name = "study",
                                                 show_labels = FALSE, dot_spacing = 0.8)

baseline_adults_species <- vizualize_collapse_dots(baseline_adults_ps, "Species",
                                                   id_col_name = "sample.id", cohort_col_name = "study",
                                                   show_labels = FALSE, dot_spacing = 0.8)
```

```{r}
baseline_children <- plot_beta_correction("study != 'Vallet' & age < 17", 
                                          ord_method = "wunifrac",
                                          phylo_obj = baseline_ps,
                                          rare_depth = 900)
```

# No stratification

```{r}
plot_beta_correction("!is.na(disease)& disease != 'none'", 
                     ord_method = "wunifrac",
                     phylo_obj = filtered_ps,
                     rare_depth = 900
)
```

```{r}
plot_beta_correction("!is.na(disease)& disease != 'none'", 
                     ord_method = "bray",
                     phylo_obj = filtered_ps,
                     rare_depth = 900
)
```

# Stratified by Age

## Adults (N = 662)

```{r}

plot_beta_correction("!is.na(disease)& disease != 'none' & study %in% c('Artacho', 'Fujimoto', 'Liu', 'Vallet')", 
                     ord_method = "wunifrac",
                     phylo_obj = filtered_ps,
                     rare_depth = 900
)

```

```{r}
plot_beta_correction("!is.na(disease)& disease != 'none' & study %in% c('Artacho', 'Fujimoto', 'Liu', 'Vallet')", 
                     ord_method = "bray",
                     phylo_obj = filtered_ps,
                     rare_depth = 900
)
```

## Children (N = 199)

```{r}
plot_beta_correction("!is.na(disease)& disease != 'none' & !(study %in% c('Artacho', 'Fujimoto', 'Liu', 'Vallet'))", 
                     ord_method = "wunifrac",
                     phylo_obj = filtered_ps,
                     rare_depth = 900
)
```

```{r}
plot_beta_correction("!is.na(disease)& disease != 'none' & !(study %in% c('Artacho', 'Fujimoto', 'Liu', 'Vallet'))", 
                     ord_method = "bray",
                     phylo_obj = filtered_ps,
                     rare_depth = 900
)
```

# Stratified by before/after engraftment

## Before engraftment (N = 442)

```{r}
plot_beta_correction("!is.na(disease)& disease != 'none' & timepoint %in% c('pre-conditioning', 'conditioning', 'transplant', 'pre-engraftment')", 
                     ord_method = "wunifrac",
                     phylo_obj = filtered_ps,
                     rare_depth = 900
)
```

```{r}
plot_beta_correction("!is.na(disease)& disease != 'none' & !(timepoint %in% c('pre-conditioning', 'conditioning', 'transplant', 'pre-engraftment'))", 
                     ord_method = "wunifrac",
                     phylo_obj = filtered_ps,
                     rare_depth = 900
)
```

# Stratified by age and timepoint

-   Adults: Artacho, Fujimoto, Jarosch, Liu, Vallet

-   Children: Ingham, Damico

```{r}
filtered_metadata <- filtered_ps@sam_data %>% as.data.frame()%>%
  unclass()%>%as.data.frame()
```

```{r}
sample_categories <- filtered_metadata %>%
  mutate(is_member = ifelse(!is.na(disease) & disease == "none", FALSE, TRUE))%>%
  mutate(Age_group = ifelse(study %in% c("Artacho", "Fujimoto", 
                                         "Jarosch", "Liu", "Vallet"),
                            "Adults", "Children"))%>%
  select(sample.id, Age_group, timepoint, is_member)%>%
  pivot_wider(id_cols = sample.id,
              names_from = c(Age_group, timepoint),
              values_from = is_member,
              values_fill = FALSE,
              names_glue = "{Age_group}_{timepoint}")

names(sample_categories)
```

```{r}
adults_preconditioning <- prune_samples(sample_categories$`Adults_pre-conditioning`, filtered_ps)
debiasm_adults_preconditioning <- debiasm_correct(adults_preconditioning)

adults_conditioning <- prune_samples(sample_categories$`Adults_conditioning`, filtered_ps)

adults_transplant<- prune_samples(sample_categories$`Adults_transplant`, filtered_ps)

adults_preengraftment <- prune_samples(sample_categories$`Adults_pre-engraftment`, filtered_ps)

adults_engraftment <- prune_samples(sample_categories$`Adults_engraftment`, filtered_ps)

adults_followup <- prune_samples(sample_categories$`Adults_follow-up`, filtered_ps)



```

```{r}
children_preconditioning <- prune_samples(sample_categories$`Children_pre-conditioning`, filtered_ps)

children_conditioning <- prune_samples(sample_categories$`Children_conditioning`, filtered_ps)

children_transplant<- prune_samples(sample_categories$`Children_transplant`, filtered_ps)

children_preengraftment <- prune_samples(sample_categories$`Children_pre-engraftment`, filtered_ps)

children_engraftment <- prune_samples(sample_categories$`Children_engraftment`, filtered_ps)

children_followup <- prune_samples(sample_categories$`Children_follow-up`, filtered_ps)
```

## Adults

### Preconditioning (N-112)

```{r}
plot_beta_correction("study != 'random'", 
                     ord_method = "wunifrac",
                     phylo_obj = adults_preconditioning,
                     rare_depth = 900
)

```

### Conditioning (N=86)

```{r}
plot_beta_correction("study != 'random'", 
                     ord_method = "wunifrac",
                     phylo_obj = adults_conditioning,
                     rare_depth = 900
)
```

### Transplant (N=78)

```{r}
plot_beta_correction("study != 'random'", 
                     ord_method = "wunifrac",
                     phylo_obj = adults_transplant,
                     rare_depth = 900
)
```

### Pre-engraftment (N=92)

```{r}
plot_beta_correction("study != 'random'", 
                     ord_method = "wunifrac",
                     phylo_obj = adults_preengraftment,
                     rare_depth = 900
)
```

### Engraftment (N=103)

```{r}
plot_beta_correction("study != 'random'", 
                     ord_method = "wunifrac",
                     phylo_obj = adults_engraftment,
                     rare_depth = 900
)
```

### Follow-up (N = 191)

```{r}
plot_beta_correction("study != 'random'", 
                     ord_method = "wunifrac",
                     phylo_obj = adults_followup,
                     rare_depth = 900
)
```

## Children

### Preconditioning (N=24)

```{r}
plot_beta_correction("study != 'random'", 
                     ord_method = "wunifrac",
                     phylo_obj = children_preconditioning,
                     rare_depth = 900
)

```

### Conditioning (N = 13)

```{r}
plot_beta_correction("study != 'random'", 
                     ord_method = "wunifrac",
                     phylo_obj = children_conditioning,
                     rare_depth = 900
)
```

### Transplant (N=11)

```{r}
# plot_beta_correction("study != 'random'", 
#                      ord_method = "wunifrac",
#                      phylo_obj = children_transplant,
#                      rare_depth = 900
#                      )
```

### Pre-engraftment (N = 26)

```{r}
plot_beta_correction("study != 'random'", 
                     ord_method = "wunifrac",
                     phylo_obj = children_preengraftment,
                     rare_depth = 900
)
```

### Engraftment (N = 24)

```{r}
plot_beta_correction("study != 'random'", 
                     ord_method = "wunifrac",
                     phylo_obj = children_engraftment,
                     rare_depth = 900
)
```

### Follow-up (N = 101)

```{r}
plot_beta_correction("study != 'random'", 
                     ord_method = "wunifrac",
                     phylo_obj = children_followup,
                     rare_depth = 900
)
```

# Stratified by age and engraftment

## Adults

### Before (N = 368)

```{r}
plot_beta_correction("!is.na(disease)& disease != 'none' & timepoint %in% c('pre-conditioning', 'conditioning', 'transplant', 'pre-engraftment') & study %in% c('Artacho', 'Fujimoto', 'Liu', 'Vallet')", 
                     ord_method = "wunifrac",
                     phylo_obj = filtered_ps,
                     rare_depth = 900
)
```

### After (N = 294)

```{r}
plot_beta_correction("!is.na(disease)& disease != 'none' & !(timepoint %in% c('pre-conditioning', 'conditioning', 'transplant', 'pre-engraftment')) & study %in% c('Artacho', 'Fujimoto', 'Liu', 'Vallet')", 
                     ord_method = "wunifrac",
                     phylo_obj = filtered_ps,
                     rare_depth = 900
)
```

## Children

### Before (N = 74)

```{r}
plot_beta_correction("!is.na(disease)& disease != 'none' & timepoint %in% c('pre-conditioning', 'conditioning', 'transplant', 'pre-engraftment') & !(study %in% c('Artacho', 'Fujimoto', 'Liu', 'Vallet'))", 
                     ord_method = "wunifrac",
                     phylo_obj = filtered_ps,
                     rare_depth = 900
)
```

### After (N = 125)

```{r}
plot_beta_correction("!is.na(disease)& disease != 'none' & !(timepoint %in% c('pre-conditioning', 'conditioning', 'transplant', 'pre-engraftment')) & !(study %in% c('Artacho', 'Fujimoto', 'Liu', 'Vallet'))", 
                     ord_method = "wunifrac",
                     phylo_obj = filtered_ps,
                     rare_depth = 900
)
```
