// SPDX-License-Identifier: GPL-3.0-or-later
// Triangles from the simulation, on their way into a UProceduralMeshComponent.
#pragma once

#include "CoreMinimal.h"

#include "dhsim/track/track.hpp"
#include "dhsim/view/car_model.hpp"

class UMaterialInterface;
class UProceduralMeshComponent;

struct FDhMesh
{
	TArray<FVector> Positions;
	TArray<FVector> Normals;
	TArray<FVector2D> UVs;
	/** Vehicles: red and green of the damage mask. Track: how much wall is near on either side. */
	TArray<FVector2D> Extra;
	TArray<FLinearColor> Colors;
	TArray<int32> Triangles;

	static FDhMesh From(const dh::game::MeshData& Mesh);
	static FDhMesh From(const std::vector<dh::game::Triangle>& Triangles);
	static FDhMesh From(const dh::game::ModelPart& Part, const std::vector<dh::game::ModelPart::Bytes4>& Mask);

	void AddTo(UProceduralMeshComponent& Component, UMaterialInterface* Material) const;
	/** The same mesh with its vertices moved or recoloured. */
	void Update(UProceduralMeshComponent& Component) const;
};
