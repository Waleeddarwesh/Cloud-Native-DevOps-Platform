{{/*
Chart name, overridable.
*/}}
{{- define "ivolve.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Fully qualified name. Truncated to 63 characters because that is the limit for
a Kubernetes DNS label, and a longer name fails at apply time rather than at
template time.
*/}}
{{- define "ivolve.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- $name := default .Chart.Name .Values.nameOverride -}}
{{- if contains $name .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- define "ivolve.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Labels applied to every object. app.kubernetes.io/* is the standard set that
kubectl, Argo and most tooling understand without configuration.
*/}}
{{- define "ivolve.labels" -}}
helm.sh/chart: {{ include "ivolve.chart" . }}
{{ include "ivolve.selectorLabels" . }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: ivolve-platform
environment: {{ .Values.global.environment }}
{{- end -}}

{{- define "ivolve.selectorLabels" -}}
app.kubernetes.io/name: {{ include "ivolve.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{/*
Per-component selector labels. Selectors are immutable on a Deployment, so
these must never include anything that changes between releases (no version,
no chart revision) or an upgrade fails with a field-immutable error.
*/}}
{{- define "ivolve.componentSelectorLabels" -}}
app.kubernetes.io/name: {{ .component }}
app.kubernetes.io/instance: {{ .root.Release.Name }}
{{- end -}}

{{/*
Resolve an image reference: global registry (if set) + repository + tag,
defaulting the tag to the chart's appVersion.
*/}}
{{- define "ivolve.image" -}}
{{- $registry := .root.Values.global.imageRegistry -}}
{{- $tag := .image.tag | default .root.Chart.AppVersion -}}
{{- if $registry -}}
{{- printf "%s/%s:%s" $registry .image.repository $tag -}}
{{- else -}}
{{- printf "%s:%s" .image.repository $tag -}}
{{- end -}}
{{- end -}}

{{- define "ivolve.serviceAccountName" -}}
{{- if .Values.serviceAccount.create -}}
{{- default (include "ivolve.fullname" .) .Values.serviceAccount.name -}}
{{- else -}}
{{- default "default" .Values.serviceAccount.name -}}
{{- end -}}
{{- end -}}
